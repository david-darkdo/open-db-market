import { describe, expect, it } from 'vitest';
import {
  buildSeoHead,
  canonicalPath,
  absoluteUrl,
  unavailableHead,
  pageHead,
  SITE_ORIGIN,
} from '@/lib/seo';
import {
  buildWebSiteJsonLd,
  buildOrganizationJsonLd,
  buildBreadcrumbJsonLd,
  buildProductJsonLd,
  buildShowroomJsonLd,
  buildServiceJsonLd,
  buildCollectionPageJsonLd,
} from '@/lib/structured-data';
import {
  escapeXml,
  buildSitemapIndexXml,
  buildUrlsetXml,
  buildSitemapIndexEntriesFromInventory,
  parseSitemapPartitionName,
  sitemapCanonicalUrl,
  SITEMAP_SHARD_SIZE,
  type EligibleSitemapInventory,
} from '@/lib/sitemap.server';
import {
  validateAndNormalizeIndexNowUrl,
  prepareIndexNowUrlBatch,
  computeIndexNowBackoffSeconds,
  submitIndexNowBatch,
} from '@/lib/indexnow.server';

const metaOf = (h: ReturnType<typeof buildSeoHead>, key: string) =>
  h.meta.find((m) => m['name'] === key || m['property'] === key)?.['content'];

describe('1. Central SEO metadata & canonical hygiene', () => {
  it('canonical always uses the production origin (https://zitromarket.com)', () => {
    const h = buildSeoHead({ title: 'Tiles', path: '/p/tiles?ref=x' });
    expect(SITE_ORIGIN).toBe('https://zitromarket.com');
    expect(h.links).toEqual([{ rel: 'canonical', href: 'https://zitromarket.com/p/tiles' }]);
    expect(metaOf(h, 'og:url')).toBe('https://zitromarket.com/p/tiles');
  });

  it('supports paginated canonical URLs (?page=N when page > 1) and strips page=1', () => {
    const page1 = buildSeoHead({ title: 'Tiles', path: '/c/tiles', page: 1 });
    expect(page1.links).toEqual([{ rel: 'canonical', href: 'https://zitromarket.com/c/tiles' }]);

    const page2 = buildSeoHead({ title: 'Tiles (Page 2)', path: '/c/tiles', page: 2 });
    expect(page2.links).toEqual([
      { rel: 'canonical', href: 'https://zitromarket.com/c/tiles?page=2' },
    ]);
    expect(metaOf(page2, 'og:url')).toBe('https://zitromarket.com/c/tiles?page=2');
  });

  it('noindex pages get no canonical and no og:url', () => {
    const h = buildSeoHead({ title: 'Cart', path: '/cart', noindex: true });
    expect(h.links).toEqual([]);
    expect(metaOf(h, 'og:url')).toBeUndefined();
    expect(metaOf(h, 'robots')).toBe('noindex, nofollow');
  });

  it('filtered views and expired showrooms emit noindex, follow without canonical', () => {
    const filtered = buildSeoHead({ title: 'Search', path: '/search', noindex: true, follow: true });
    expect(metaOf(filtered, 'robots')).toBe('noindex, follow');
    expect(filtered.links).toEqual([]);

    const expiredShowroom = buildSeoHead({
      title: 'Expired Showroom',
      path: '/s/expired-seller',
      noindex: true,
      follow: true,
    });
    expect(metaOf(expiredShowroom, 'robots')).toBe('noindex, follow');
    expect(expiredShowroom.links).toEqual([]);
  });

  it('unavailableHead returns noindex, nofollow for missing records', () => {
    const h = unavailableHead('Product unavailable');
    expect(metaOf(h, 'robots')).toBe('noindex, nofollow');
    expect(h.links).toEqual([]);
  });

  it('private routes using pageHead with noindex emit noindex, nofollow', () => {
    const sellHead = pageHead('Seller centre', 'Manage your Zitro Market showroom.', {
      noindex: true,
    });
    expect(metaOf(sellHead, 'robots')).toBe('noindex, nofollow');
    expect(sellHead.links).toEqual([]);
  });

  it('relative media become absolute share images', () => {
    expect(metaOf(buildSeoHead({ title: 'x', image: '/media/a.jpg' }), 'og:image')).toBe(
      'https://zitromarket.com/media/a.jpg'
    );
    expect(absoluteUrl('https://cdn.example/x.jpg')).toBe('https://cdn.example/x.jpg');
  });

  it('appends the brand once and trims descriptions to 160 chars', () => {
    const h = buildSeoHead({ title: 'Tiles', description: 'a '.repeat(200) });
    expect(metaOf(h, 'title') ?? h.meta[0]?.['title']).toBe('Tiles | Zitro Market');
    expect(metaOf(h, 'description')!.length).toBeLessThanOrEqual(160);
  });

  it('normalises paths by stripping query strings, hashes, and trailing slashes', () => {
    expect(canonicalPath('/s/shop/')).toBe('/s/shop');
    expect(canonicalPath('/c/tiles/floor-tiles/?sort=new#top')).toBe('/c/tiles/floor-tiles');
    expect(canonicalPath('')).toBe('/');
  });

  it('escapes JSON-LD so it cannot break out of the script tag', () => {
    const h = buildSeoHead({ title: 'x', jsonLd: [{ '@type': 'Thing', name: '</script>' }] });
    expect(h.scripts[0]?.children).not.toContain('</script>');
  });
});

describe('2. Sitemap architecture, sharding, and eligibility rules', () => {
  it('escapes XML special characters properly', () => {
    expect(escapeXml(`https://zitromarket.com/p/a&b<c>d"e'f`)).toBe(
      'https://zitromarket.com/p/a&amp;b&lt;c&gt;d&quot;e&apos;f'
    );
  });

  it('always builds canonical sitemap URLs using SITE_ORIGIN', () => {
    expect(sitemapCanonicalUrl('/p/spanish-porcelain-tile/?utm=preview')).toBe(
      'https://zitromarket.com/p/spanish-porcelain-tile'
    );
  });

  it('parses valid sitemap partition names and rejects invalid names', () => {
    expect(parseSitemapPartitionName('static.xml')).toEqual({ kind: 'static' });
    expect(parseSitemapPartitionName('categories.xml')).toEqual({ kind: 'categories' });
    expect(parseSitemapPartitionName('products-1.xml')).toEqual({ kind: 'products', shard: 1 });
    expect(parseSitemapPartitionName('showrooms-2.xml')).toEqual({ kind: 'showrooms', shard: 2 });
    expect(parseSitemapPartitionName('services-12.xml')).toEqual({ kind: 'services', shard: 12 });
    expect(parseSitemapPartitionName('products-0.xml')).toBeNull();
    expect(parseSitemapPartitionName('search.xml')).toBeNull();
    expect(parseSitemapPartitionName('../secret.xml')).toBeNull();
  });

  it('generates valid <sitemapindex> and <urlset> XML and never includes /search or private routes', () => {
    const mockInventory: EligibleSitemapInventory = {
      staticEntries: [
        { loc: 'https://zitromarket.com/', lastmod: '2026-10-30T00:00:00.000Z' },
        { loc: 'https://zitromarket.com/services', lastmod: '2026-10-30T00:00:00.000Z' },
      ],
      categoryEntries: [
        { loc: 'https://zitromarket.com/c/tiles', lastmod: '2026-10-30T00:00:00.000Z' },
        { loc: 'https://zitromarket.com/c/tiles/floor-tiles', lastmod: '2026-10-30T00:00:00.000Z' },
      ],
      productEntries: [
        { loc: 'https://zitromarket.com/p/glazed-tile-60x60', lastmod: '2026-10-30T00:00:00.000Z' },
      ],
      showroomEntries: [
        { loc: 'https://zitromarket.com/s/solidas-tiles', lastmod: '2026-10-30T00:00:00.000Z' },
      ],
      serviceEntries: [
        { loc: 'https://zitromarket.com/service/master-tiler', lastmod: '2026-10-30T00:00:00.000Z' },
      ],
      diagnostics: {
        totalPublishedProducts: 2,
        eligibleProducts: 1,
        excludedProductsInactiveSellerOrEntitlement: 1,
        totalPublishedServices: 1,
        eligibleServices: 1,
        excludedServicesInactiveSellerOrEntitlement: 0,
        totalStorefronts: 2,
        eligibleShowrooms: 1,
        totalActiveCategories: 34,
        eligibleCategories: 1,
        totalActiveSubcategories: 100,
        eligibleSubcategories: 1,
        productsMissingDescription: 0,
        servicesMissingDescription: 0,
        showroomsMissingBio: 0,
      },
    };

    const indexEntries = buildSitemapIndexEntriesFromInventory(mockInventory);
    const indexXml = buildSitemapIndexXml(indexEntries);

    expect(indexXml).toContain('<sitemapindex xmlns="http://www.sitemaps.org/schemas/sitemap/0.9">');
    expect(indexXml).toContain('https://zitromarket.com/sitemaps/static.xml');
    expect(indexXml).toContain('https://zitromarket.com/sitemaps/categories.xml');
    expect(indexXml).toContain('https://zitromarket.com/sitemaps/products-1.xml');
    expect(indexXml).toContain('https://zitromarket.com/sitemaps/showrooms-1.xml');
    expect(indexXml).toContain('https://zitromarket.com/sitemaps/services-1.xml');

    const staticXml = buildUrlsetXml(mockInventory.staticEntries);
    expect(staticXml).toContain('<loc>https://zitromarket.com/</loc>');
    expect(staticXml).toContain('<loc>https://zitromarket.com/services</loc>');
    expect(staticXml).not.toContain('/search');
    expect(staticXml).not.toContain('/admin');
    expect(staticXml).not.toContain('/sell');
  });

  it('shards product sitemaps cleanly when URL count exceeds SITEMAP_SHARD_SIZE', () => {
    const manyProducts = Array.from({ length: SITEMAP_SHARD_SIZE + 5 }, (_, idx) => ({
      loc: `https://zitromarket.com/p/item-${idx + 1}`,
      lastmod: '2026-10-30T00:00:00.000Z',
    }));

    const inv: EligibleSitemapInventory = {
      staticEntries: [{ loc: 'https://zitromarket.com/' }],
      categoryEntries: [],
      productEntries: manyProducts,
      showroomEntries: [],
      serviceEntries: [],
      diagnostics: {
        totalPublishedProducts: manyProducts.length,
        eligibleProducts: manyProducts.length,
        excludedProductsInactiveSellerOrEntitlement: 0,
        totalPublishedServices: 0,
        eligibleServices: 0,
        excludedServicesInactiveSellerOrEntitlement: 0,
        totalStorefronts: 0,
        eligibleShowrooms: 0,
        totalActiveCategories: 0,
        eligibleCategories: 0,
        totalActiveSubcategories: 0,
        eligibleSubcategories: 0,
        productsMissingDescription: 0,
        servicesMissingDescription: 0,
        showroomsMissingBio: 0,
      },
    };

    const indexEntries = buildSitemapIndexEntriesFromInventory(inv);
    const locs = indexEntries.map((e) => e.loc);
    expect(locs).toContain('https://zitromarket.com/sitemaps/products-1.xml');
    expect(locs).toContain('https://zitromarket.com/sitemaps/products-2.xml');
  });
});

describe('3. Schema.org JSON-LD structured data builders', () => {
  it('builds WebSite with SearchAction and Organization JSON-LD', () => {
    const website = buildWebSiteJsonLd();
    expect(website['@type']).toBe('WebSite');
    expect((website['potentialAction'] as any)?.['@type']).toBe('SearchAction');
    expect((website['potentialAction'] as any)?.target?.urlTemplate).toBe(
      'https://zitromarket.com/search?q={search_term_string}'
    );

    const org = buildOrganizationJsonLd();
    expect(org['@type']).toBe('Organization');
    expect(org['url']).toBe('https://zitromarket.com/');
  });

  it('builds sequential BreadcrumbList positions (1, 2, 3...)', () => {
    const bc = buildBreadcrumbJsonLd([
      { name: 'Home', path: '/' },
      { name: 'Tiles & Flooring', path: '/c/tiles' },
      { name: 'Floor Tiles', path: '/c/tiles/floor-tiles' },
    ]);
    expect(bc).not.toBeNull();
    const elements = (bc as any).itemListElement as Array<any>;
    expect(elements.map((e) => e.position)).toEqual([1, 2, 3]);
    expect(elements[2].item).toBe('https://zitromarket.com/c/tiles/floor-tiles');
  });

  it('includes Offer in Product JSON-LD only when valid price and currency exist', () => {
    const withPrice = buildProductJsonLd({
      id: 'prod-1',
      slug: 'royal-porcelain-tile',
      title: 'Royal Porcelain Tile 60x60',
      description: 'High gloss porcelain floor tile.',
      amount: 9500,
      currencyCode: 'NGN',
      sellerName: 'Solidas Tiles and Marble',
      sellerSlug: 'solidas-tiles',
    });
    expect(withPrice['@type']).toBe('Product');
    expect((withPrice['offers'] as any)?.['@type']).toBe('Offer');
    expect((withPrice['offers'] as any)?.price).toBe('9500');
    expect((withPrice['offers'] as any)?.priceCurrency).toBe('NGN');
    expect((withPrice['offers'] as any)?.availability).toBe('https://schema.org/InStock');
    expect(withPrice['aggregateRating']).toBeUndefined();

    const withoutPrice = buildProductJsonLd({
      slug: 'quote-only-item',
      title: 'Custom Marble Slab',
      amount: 0,
      currencyCode: 'NGN',
    });
    expect(withoutPrice['offers']).toBeUndefined();
  });

  it('emits Brand only when genuine brand exists and never falls back to seller name', () => {
    // 1. With genuine brand
    const withBrand = buildProductJsonLd({
      id: 'prod-with-brand',
      slug: 'bosch-drill',
      title: 'Bosch Professional Cordless Drill',
      amount: 85000,
      currencyCode: 'NGN',
      sellerName: 'Hardware Superstore Abuja',
      sellerSlug: 'hardware-superstore',
      brand: 'Bosch',
    });
    expect(withBrand['brand']).toEqual({
      '@type': 'Brand',
      name: 'Bosch',
    });
    expect((withBrand['offers'] as any)?.seller?.name).toBe('Hardware Superstore Abuja');

    // 2. Without genuine brand (brand undefined) — brand must NOT be seller name
    const withoutBrand = buildProductJsonLd({
      id: 'prod-unbranded',
      slug: 'security-door-steel',
      title: 'Turkish Armoured Security Door',
      amount: 450000,
      currencyCode: 'NGN',
      sellerName: 'De Enreach Concept',
      sellerSlug: 'de-enreach-concept',
      brand: undefined,
    });
    expect(withoutBrand['brand']).toBeUndefined();
    // Seller is still properly credited in Offer.seller
    expect((withoutBrand['offers'] as any)?.seller?.name).toBe('De Enreach Concept');
  });

  it('fully qualifies image URLs with SITE_ORIGIN in Product, Showroom, and Service JSON-LD', () => {
    // Product images
    const prod = buildProductJsonLd({
      slug: 'test-product',
      title: 'Test Product',
      images: ['listings/door1.jpg', '/media/door2.jpg'],
    });
    const prodImages = prod['image'] as string[];
    expect(prodImages[0]).toBe('https://zitromarket.com/media/listings/door1.jpg');
    expect(prodImages[1]).toBe('https://zitromarket.com/media/door2.jpg');

    // Showroom logo and cover
    const showroom = buildShowroomJsonLd({
      slug: 'my-store',
      name: 'My Store',
      avatarPath: 'avatars/store.png',
      coverPath: '/media/covers/store.jpg',
    });
    expect(showroom['logo']).toBe('https://zitromarket.com/media/avatars/store.png');
    const showroomImages = showroom['image'] as string[];
    expect(showroomImages[0]).toBe('https://zitromarket.com/media/avatars/store.png');
    expect(showroomImages[1]).toBe('https://zitromarket.com/media/covers/store.jpg');

    // Service images
    const svc = buildServiceJsonLd({
      slug: 'plumbing-service',
      title: 'Plumbing Repairs',
      images: ['services/plumb.jpg'],
    });
    const svcImages = svc['image'] as string[];
    expect(svcImages[0]).toBe('https://zitromarket.com/media/services/plumb.jpg');
  });

  it('builds Showroom JSON-LD and never leaks private seller fields', () => {
    const showroom = buildShowroomJsonLd({
      slug: 'oniks365',
      name: 'Oniks365 Sanitary Ware',
      description: 'Luxury sanitary ware showroom in Abuja.',
      city: 'Abuja',
      state: 'FCT',
      countryCode: 'NG',
    });
    expect(showroom['@type']).toBe('LocalBusiness');
    expect((showroom['address'] as any)?.addressLocality).toBe('Abuja');
    const serialized = JSON.stringify(showroom);
    expect(serialized).not.toContain('whatsapp');
    expect(serialized).not.toContain('email');
    expect(serialized).not.toContain('phone');
  });

  it('builds Service and CollectionPage JSON-LD accurately', () => {
    const svc = buildServiceJsonLd({
      slug: 'professional-tiling',
      title: 'Professional Tile Installation',
      startingPrice: 25000,
      currencyCode: 'NGN',
      providerName: 'Master Tilers NG',
      providerSlug: 'master-tilers',
      city: 'Lagos',
    });
    expect(svc['@type']).toBe('Service');
    expect((svc['provider'] as any)?.name).toBe('Master Tilers NG');
    expect((svc['provider'] as any)?.['@type']).toBe('LocalBusiness');
    expect((svc['provider'] as any)?.address?.addressLocality).toBe('Lagos');
    expect((svc['offers'] as any)?.price).toBe('25000');

    const col = buildCollectionPageJsonLd({
      name: 'Tiles & Flooring',
      path: '/c/tiles',
      page: 2,
      items: [{ name: 'Tile A', url: '/p/tile-a' }],
    });
    expect(col['@type']).toBe('CollectionPage');
    expect(col['url']).toBe('https://zitromarket.com/c/tiles?page=2');
  });
});

describe('4. IndexNow validation, deduplication, and resilience', () => {
  it('validates canonical URLs under https://zitromarket.com and rejects external/private URLs', () => {
    expect(validateAndNormalizeIndexNowUrl('https://zitromarket.com/p/tile-1/?ref=share')).toBe(
      'https://zitromarket.com/p/tile-1'
    );
    expect(validateAndNormalizeIndexNowUrl('/c/tiles/')).toBe('https://zitromarket.com/c/tiles');
    expect(validateAndNormalizeIndexNowUrl('https://open-market.vercel.app/p/tile-1')).toBeNull();
    expect(validateAndNormalizeIndexNowUrl('https://evil.example/p/tile-1')).toBeNull();
    expect(validateAndNormalizeIndexNowUrl('https://zitromarket.com/search?q=tiles')).toBeNull();
    expect(validateAndNormalizeIndexNowUrl('https://zitromarket.com/admin/seo')).toBeNull();
    expect(validateAndNormalizeIndexNowUrl('https://zitromarket.com/sell')).toBeNull();
  });

  it('deduplicates repeated URLs in the same batch', () => {
    const batch = prepareIndexNowUrlBatch([
      'https://zitromarket.com/p/door-1',
      '/p/door-1/',
      'https://zitromarket.com/p/door-1?utm_source=x',
      'https://zitromarket.com/c/doors',
      'https://zitromarket.com/search?q=doors',
    ]);
    expect(batch).toEqual([
      'https://zitromarket.com/p/door-1',
      'https://zitromarket.com/c/doors',
    ]);
  });

  it('handles missing INDEXNOW_KEY gracefully without throwing', async () => {
    const res = await submitIndexNowBatch(['https://zitromarket.com/p/door-1'], {
      keyOverride: null,
      enforceCooldown: false,
    });
    expect(res.configured).toBe(false);
    expect(res.accepted).toBe(false);
    expect(res.submittedCount).toBe(0);
  });

  it('computes bounded exponential backoff for retry attempts', () => {
    expect(computeIndexNowBackoffSeconds(1)).toBe(60);
    expect(computeIndexNowBackoffSeconds(2)).toBe(120);
    expect(computeIndexNowBackoffSeconds(3)).toBe(240);
    expect(computeIndexNowBackoffSeconds(20)).toBeLessThanOrEqual(3600 * 6);
  });
});
