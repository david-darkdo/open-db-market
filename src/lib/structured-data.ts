import { SITE_NAME, SITE_ORIGIN, DEFAULT_SHARE_IMAGE, absoluteUrl, canonicalPath, cleanText } from './seo.ts';
import { publicMediaUrl } from './format.ts';

export interface BreadcrumbItem {
  name: string;
  path: string;
}

/**
 * Global WebSite + SearchAction Schema.org JSON-LD for Zitro Market.
 */
export function buildWebSiteJsonLd(): Record<string, unknown> {
  return {
    '@context': 'https://schema.org',
    '@type': 'WebSite',
    '@id': `${SITE_ORIGIN}/#website`,
    name: SITE_NAME,
    url: `${SITE_ORIGIN}/`,
    description:
      'Discover verified products, service providers, and merchant showrooms across building materials, home & living, electronics, fashion, and professional services on Zitro Market.',
    potentialAction: {
      '@type': 'SearchAction',
      target: {
        '@type': 'EntryPoint',
        urlTemplate: `${SITE_ORIGIN}/search?q={search_term_string}`,
      },
      'query-input': 'required name=search_term_string',
    },
  };
}

/**
 * Global Organization Schema.org JSON-LD for Zitro Market.
 */
export function buildOrganizationJsonLd(): Record<string, unknown> {
  return {
    '@context': 'https://schema.org',
    '@type': 'Organization',
    '@id': `${SITE_ORIGIN}/#organization`,
    name: SITE_NAME,
    url: `${SITE_ORIGIN}/`,
    logo: {
      '@type': 'ImageObject',
      url: DEFAULT_SHARE_IMAGE,
    },
  };
}

/**
 * BreadcrumbList Schema.org JSON-LD from an ordered list of { name, path } crumbs.
 */
export function buildBreadcrumbJsonLd(items: BreadcrumbItem[]): Record<string, unknown> | null {
  const valid = items
    .map((item) => ({
      name: cleanText(item.name, 120),
      path: item.path ? canonicalPath(item.path) : '/',
    }))
    .filter((item) => Boolean(item.name));

  if (valid.length === 0) return null;

  return {
    '@context': 'https://schema.org',
    '@type': 'BreadcrumbList',
    itemListElement: valid.map((item, idx) => ({
      '@type': 'ListItem',
      position: idx + 1,
      name: item.name,
      item: `${SITE_ORIGIN}${item.path}`,
    })),
  };
}

/**
 * Resolves a storage path, site-relative media path, or absolute URL to a fully qualified URL.
 */
function resolveStructuredDataMediaUrl(img: string | null | undefined): string | null {
  if (!img) return null;
  if (/^https?:\/\//i.test(img)) return img;
  if (img.startsWith('/media/')) return absoluteUrl(img);
  const mediaPath = publicMediaUrl(img) || img;
  return absoluteUrl(mediaPath);
}

export interface ProductJsonLdInput {
  id?: string | null | undefined;
  slug: string;
  title: string;
  description?: string | null | undefined;
  images?: (string | null | undefined)[] | undefined;
  amount?: number | string | null | undefined;
  priceNgn?: number | string | null | undefined;
  currencyCode?: string | null | undefined;
  categoryName?: string | null | undefined;
  subcategoryName?: string | null | undefined;
  sellerName?: string | null | undefined;
  sellerSlug?: string | null | undefined;
  brand?: string | null | undefined;
}

/**
 * Product Schema.org JSON-LD with Offer only when real price and currency exist.
 * Never fabricates ratings, reviews, stock counts, GTIN/MPN, or shipping details.
 * Genuine product brand only (never automatically maps seller to brand).
 * Fully qualifies all image URLs with SITE_ORIGIN.
 */
export function buildProductJsonLd(input: ProductJsonLdInput): Record<string, unknown> {
  const url = `${SITE_ORIGIN}${canonicalPath(`/p/${input.slug}`)}`;
  const images = (input.images ?? [])
    .map(resolveStructuredDataMediaUrl)
    .filter((u): u is string => Boolean(u));

  const rawAmount =
    input.amount !== null && input.amount !== undefined && Number(input.amount) > 0
      ? Number(input.amount)
      : input.priceNgn !== null && input.priceNgn !== undefined && Number(input.priceNgn) > 0
        ? Number(input.priceNgn)
        : null;
  const currency = cleanText(input.currencyCode || (rawAmount !== null ? 'NGN' : ''), 10).toUpperCase();

  const schema: Record<string, unknown> = {
    '@context': 'https://schema.org',
    '@type': 'Product',
    name: cleanText(input.title, 150),
    url,
  };

  const desc = cleanText(input.description, 500);
  if (desc) {
    schema['description'] = desc;
  }

  if (images.length > 0) {
    schema['image'] = images;
  }

  if (input.id) {
    schema['sku'] = String(input.id);
  }

  const categoryLabel = [cleanText(input.categoryName, 80), cleanText(input.subcategoryName, 80)]
    .filter(Boolean)
    .join(' > ');
  if (categoryLabel) {
    schema['category'] = categoryLabel;
  }

  // Genuine product brand only: never fall back to sellerName.
  const genuineBrand = cleanText(input.brand, 100);
  if (genuineBrand) {
    schema['brand'] = {
      '@type': 'Brand',
      name: genuineBrand,
    };
  }

  if (rawAmount !== null && Number.isFinite(rawAmount) && rawAmount > 0 && currency) {
    const offer: Record<string, unknown> = {
      '@type': 'Offer',
      url,
      priceCurrency: currency,
      price: rawAmount.toFixed(2).replace(/\.00$/, ''),
      availability: 'https://schema.org/InStock',
    };

    if (input.sellerName) {
      offer['seller'] = {
        '@type': 'Organization',
        name: cleanText(input.sellerName, 120),
        ...(input.sellerSlug
          ? { url: `${SITE_ORIGIN}${canonicalPath(`/s/${input.sellerSlug}`)}` }
          : {}),
      };
    }

    schema['offers'] = offer;
  }

  return schema;
}

export interface ShowroomJsonLdInput {
  slug: string;
  name: string;
  description?: string | null | undefined;
  tagline?: string | null | undefined;
  avatarPath?: string | null | undefined;
  coverPath?: string | null | undefined;
  city?: string | null | undefined;
  state?: string | null | undefined;
  countryCode?: string | null | undefined;
}

/**
 * Showroom Schema.org JSON-LD (LocalBusiness when location exists, Organization otherwise).
 * Fully qualifies all image URLs with SITE_ORIGIN.
 * Never exposes private seller fields (email, phone, whatsapp, user_id).
 */
export function buildShowroomJsonLd(input: ShowroomJsonLdInput): Record<string, unknown> {
  const url = `${SITE_ORIGIN}${canonicalPath(`/s/${input.slug}`)}`;
  const hasLocation = Boolean(input.city || input.state || input.countryCode);

  const logoUrl = resolveStructuredDataMediaUrl(input.avatarPath);
  const coverUrl = resolveStructuredDataMediaUrl(input.coverPath);
  const images = [logoUrl, coverUrl].filter((u): u is string => Boolean(u));

  const schema: Record<string, unknown> = {
    '@context': 'https://schema.org',
    '@type': hasLocation ? 'LocalBusiness' : 'Organization',
    name: cleanText(input.name, 140),
    url,
  };

  const desc = cleanText(input.description || input.tagline, 500);
  if (desc) {
    schema['description'] = desc;
  }

  if (logoUrl) {
    schema['logo'] = logoUrl;
  }
  if (images.length > 0) {
    schema['image'] = images;
  }

  if (hasLocation) {
    const address: Record<string, unknown> = {
      '@type': 'PostalAddress',
    };
    if (input.city) address['addressLocality'] = cleanText(input.city, 80);
    if (input.state) address['addressRegion'] = cleanText(input.state, 80);
    if (input.countryCode) address['addressCountry'] = cleanText(input.countryCode, 10);
    schema['address'] = address;
  }

  return schema;
}

export interface ServiceJsonLdInput {
  slug: string;
  title: string;
  description?: string | null | undefined;
  images?: (string | null | undefined)[] | undefined;
  startingPrice?: number | string | null | undefined;
  currencyCode?: string | null | undefined;
  categoryName?: string | null | undefined;
  subcategoryName?: string | null | undefined;
  providerName?: string | null | undefined;
  providerSlug?: string | null | undefined;
  city?: string | null | undefined;
  state?: string | null | undefined;
  serviceArea?: string | null | undefined;
  countryCode?: string | null | undefined;
}

/**
 * Service Schema.org JSON-LD with real provider, areaServed, and starting price Offer.
 * Fully qualifies all image URLs with SITE_ORIGIN.
 */
export function buildServiceJsonLd(input: ServiceJsonLdInput): Record<string, unknown> {
  const url = `${SITE_ORIGIN}${canonicalPath(`/service/${input.slug}`)}`;
  const images = (input.images ?? [])
    .map(resolveStructuredDataMediaUrl)
    .filter((u): u is string => Boolean(u));

  const schema: Record<string, unknown> = {
    '@context': 'https://schema.org',
    '@type': 'Service',
    name: cleanText(input.title, 150),
    url,
  };

  const desc = cleanText(input.description, 500);
  if (desc) {
    schema['description'] = desc;
  }

  if (images.length > 0) {
    schema['image'] = images;
  }

  const serviceType = cleanText(input.subcategoryName || input.categoryName, 100);
  if (serviceType) {
    schema['serviceType'] = serviceType;
  }

  if (input.providerName) {
    const hasAddress = Boolean(input.city || input.state || input.countryCode);
    const provider: Record<string, unknown> = {
      '@type': hasAddress ? 'LocalBusiness' : 'Organization',
      name: cleanText(input.providerName, 120),
      ...(input.providerSlug
        ? { url: `${SITE_ORIGIN}${canonicalPath(`/s/${input.providerSlug}`)}` }
        : {}),
    };
    if (hasAddress) {
      const address: Record<string, unknown> = { '@type': 'PostalAddress' };
      if (input.city) address['addressLocality'] = cleanText(input.city, 80);
      if (input.state) address['addressRegion'] = cleanText(input.state, 80);
      if (input.countryCode) address['addressCountry'] = cleanText(input.countryCode, 10);
      provider['address'] = address;
    }
    schema['provider'] = provider;
  }

  const areaParts = [
    cleanText(input.serviceArea, 80),
    cleanText(input.city, 80),
    cleanText(input.state, 80),
    cleanText(input.countryCode, 10),
  ].filter(Boolean);

  if (areaParts.length > 0) {
    schema['areaServed'] = Array.from(new Set(areaParts)).join(', ');
  }

  const rawPrice =
    input.startingPrice !== null &&
    input.startingPrice !== undefined &&
    Number(input.startingPrice) > 0
      ? Number(input.startingPrice)
      : null;
  const currency = cleanText(input.currencyCode || (rawPrice !== null ? 'NGN' : ''), 10).toUpperCase();

  if (rawPrice !== null && Number.isFinite(rawPrice) && rawPrice > 0 && currency) {
    schema['offers'] = {
      '@type': 'Offer',
      url,
      priceCurrency: currency,
      price: rawPrice.toFixed(2).replace(/\.00$/, ''),
    };
  }

  return schema;
}

export interface CollectionPageJsonLdInput {
  name: string;
  description?: string | null | undefined;
  path: string;
  page?: number | undefined;
  items?: { name: string; url: string }[] | undefined;
}

/**
 * CollectionPage Schema.org JSON-LD for category and subcategory landing pages.
 */
export function buildCollectionPageJsonLd(input: CollectionPageJsonLdInput): Record<string, unknown> {
  const base = canonicalPath(input.path);
  const pageSuffix = input.page && input.page > 1 ? `?page=${Math.floor(input.page)}` : '';
  const url = `${SITE_ORIGIN}${base}${pageSuffix}`;

  const schema: Record<string, unknown> = {
    '@context': 'https://schema.org',
    '@type': 'CollectionPage',
    name: cleanText(input.name, 140),
    url,
  };

  const desc = cleanText(input.description, 300);
  if (desc) {
    schema['description'] = desc;
  }

  if (input.items && input.items.length > 0) {
    schema['mainEntity'] = {
      '@type': 'ItemList',
      numberOfItems: input.items.length,
      itemListElement: input.items.slice(0, 24).map((item, idx) => ({
        '@type': 'ListItem',
        position: idx + 1,
        name: cleanText(item.name, 140),
        url: item.url.startsWith('http') ? item.url : `${SITE_ORIGIN}${canonicalPath(item.url)}`,
      })),
    };
  }

  return schema;
}
