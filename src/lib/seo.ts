/**
 * Central SEO metadata builder. Every public route builds its <head> through
 * `buildSeoHead` (or the legacy `pageHead` wrapper) so canonical URLs, social
 * tags, robots directives and structured data stay consistent.
 *
 * Canonical/og URLs always use the fixed production origin (SITE_ORIGIN),
 * never the request origin, so preview hosts can never become canonical.
 * Future extensions (JSON-LD builders, breadcrumbs, sitemaps, IndexNow) should
 * reuse `absoluteUrl` and `canonicalPath` helpers below.
 */

export const SITE_ORIGIN = 'https://zitromarket.com';
export const SITE_NAME = 'Zitro Market';
export const DEFAULT_SHARE_IMAGE = `${SITE_ORIGIN}/icon-512.png`;
const TITLE_MAX = 70;
const DESCRIPTION_MAX = 160;

export type SeoInput = {
  title: string;
  /** When true, `title` is already formatted and budgeted (e.g. automatic product SEO title) and must not be clipped at TITLE_MAX. */
  rawTitle?: boolean;
  description?: string | null;
  /** Path (e.g. `/p/my-slug`) used for canonical + og:url. Omit for non-indexable pages. */
  path?: string | undefined;
  /** Optional 1-based page number for paginated indexable landing pages (adds ?page=N when page > 1). */
  page?: number | undefined;
  /** Absolute URL or site-relative path (e.g. `/media/...`). */
  image?: string | null;
  type?: 'website' | 'product' | 'profile' | 'article';
  noindex?: boolean;
  /** With noindex: still let crawlers follow links (filtered/search views). */
  follow?: boolean;
  /** schema.org objects rendered as JSON-LD scripts. */
  jsonLd?: Array<Record<string, unknown>>;
};

/** Collapse whitespace and trim to a max length at a word boundary. */
export function cleanText(value: string | null | undefined, max = DESCRIPTION_MAX): string {
  const text = (value ?? '').replace(/\s+/g, ' ').trim();
  if (text.length <= max) return text;
  const cut = text.slice(0, max - 1);
  const space = cut.lastIndexOf(' ');
  return `${(space > max * 0.6 ? cut.slice(0, space) : cut).trimEnd()}…`;
}

/** Normalise a path: leading slash, no trailing slash (except root), no query/hash. */
export function canonicalPath(path: string): string {
  const bare = path.split(/[?#]/)[0] || '/';
  const withSlash = bare.startsWith('/') ? bare : `/${bare}`;
  return withSlash.length > 1 ? withSlash.replace(/\/+$/, '') : '/';
}

/** Resolve a site-relative path or absolute URL against SITE_ORIGIN. */
export function absoluteUrl(pathOrUrl: string): string {
  if (/^https?:\/\//i.test(pathOrUrl)) return pathOrUrl;
  return `${SITE_ORIGIN}${pathOrUrl.startsWith('/') ? '' : '/'}${pathOrUrl}`;
}

function fullTitle(title: string, rawTitle = false): string {
  if (rawTitle) {
    const normalized = (title ?? '').replace(/\s+/g, ' ').trim();
    if (!normalized) return SITE_NAME;
    return normalized.toLowerCase().includes(SITE_NAME.toLowerCase()) ? normalized : `${normalized} | ${SITE_NAME}`;
  }
  const base = cleanText(title, TITLE_MAX) || SITE_NAME;
  return base.toLowerCase().includes(SITE_NAME.toLowerCase()) ? base : `${base} | ${SITE_NAME}`;
}

export function buildSeoHead(input: SeoInput) {
  const title = fullTitle(input.title, input.rawTitle);
  const description = cleanText(input.description) || `Discover products and services on ${SITE_NAME}.`;
  const image = input.image ? absoluteUrl(input.image) : DEFAULT_SHARE_IMAGE;
  const pageSuffix = input.page && input.page > 1 ? `?page=${Math.floor(input.page)}` : '';
  const url = input.path && !input.noindex ? `${absoluteUrl(canonicalPath(input.path))}${pageSuffix}` : null;

  const meta: Array<Record<string, string>> = [
    { title },
    { name: 'description', content: description },
    { property: 'og:site_name', content: SITE_NAME },
    { property: 'og:title', content: title },
    { property: 'og:description', content: description },
    { property: 'og:type', content: input.type ?? 'website' },
    { property: 'og:image', content: image },
    { name: 'twitter:card', content: 'summary_large_image' },
    { name: 'twitter:title', content: title },
    { name: 'twitter:description', content: description },
    { name: 'twitter:image', content: image },
    { name: 'robots', content: input.noindex ? (input.follow ? 'noindex, follow' : 'noindex, nofollow') : 'index, follow, max-image-preview:large' },
  ];
  if (url) meta.push({ property: 'og:url', content: url });

  const links = url ? [{ rel: 'canonical', href: url }] : [];
  const scripts = (input.jsonLd ?? []).map((obj) => ({
    type: 'application/ld+json',
    // Escape "<" so data can never close the script tag.
    children: JSON.stringify({ '@context': 'https://schema.org', ...obj }).replace(/</g, '\\u003c'),
  }));
  return { meta, links, scripts };
}

/** Head for a public page whose record was missing or failed to load. */
export function unavailableHead(label = 'Page unavailable') {
  return buildSeoHead({ title: label, description: `This page is not available on ${SITE_NAME}.`, noindex: true });
}

/** Legacy wrapper kept for existing callers; prefer buildSeoHead with a `path`. */
export function pageHead(
  title: string,
  description: string,
  opts: { noindex?: boolean; follow?: boolean; type?: string; path?: string; image?: string | null } = {},
) {
  const input: SeoInput = { title, description };
  if (opts.noindex !== undefined) input.noindex = opts.noindex;
  if (opts.follow !== undefined) input.follow = opts.follow;
  if (opts.type) input.type = opts.type as NonNullable<SeoInput['type']>;
  if (opts.path) input.path = opts.path;
  if (opts.image !== undefined) input.image = opts.image;
  return buildSeoHead(input);
}
