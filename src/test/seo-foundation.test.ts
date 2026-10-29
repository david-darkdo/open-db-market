import { describe, expect, it } from 'vitest';
import { buildSeoHead, canonicalPath, absoluteUrl, SITE_ORIGIN } from '@/lib/seo';

const metaOf = (h: ReturnType<typeof buildSeoHead>, key: string) =>
  h.meta.find((m) => m.name === key || m.property === key)?.content;

describe('central SEO head', () => {
  it('canonical always uses the production origin', () => {
    const h = buildSeoHead({ title: 'Tiles', path: '/p/tiles?ref=x' });
    expect(SITE_ORIGIN).toBe('https://zitromarket.com');
    expect(h.links).toEqual([{ rel: 'canonical', href: 'https://zitromarket.com/p/tiles' }]);
    expect(metaOf(h, 'og:url')).toBe('https://zitromarket.com/p/tiles');
  });
  it('noindex pages get no canonical', () => {
    const h = buildSeoHead({ title: 'Cart', path: '/cart', noindex: true });
    expect(h.links).toEqual([]);
    expect(metaOf(h, 'robots')).toBe('noindex, nofollow');
  });
  it('filtered views are noindex but followable', () => {
    expect(metaOf(buildSeoHead({ title: 'x', noindex: true, follow: true }), 'robots')).toBe('noindex, follow');
  });
  it('relative media become absolute share images', () => {
    expect(metaOf(buildSeoHead({ title: 'x', image: '/media/a.jpg' }), 'og:image')).toBe('https://zitromarket.com/media/a.jpg');
    expect(absoluteUrl('https://cdn.example/x.jpg')).toBe('https://cdn.example/x.jpg');
  });
  it('appends the brand once and trims descriptions to 160 chars', () => {
    const h = buildSeoHead({ title: 'Tiles', description: 'a '.repeat(200) });
    expect(metaOf(h, 'title') ?? h.meta[0].title).toBe('Tiles | Zitro Market');
    expect(metaOf(h, 'description')!.length).toBeLessThanOrEqual(160);
  });
  it('normalises paths', () => {
    expect(canonicalPath('/s/shop/')).toBe('/s/shop');
    expect(canonicalPath('')).toBe('/');
  });
  it('escapes JSON-LD so it cannot break out of the script tag', () => {
    const h = buildSeoHead({ title: 'x', jsonLd: [{ '@type': 'Thing', name: '</script>' }] });
    expect(h.scripts[0].children).not.toContain('</script>');
  });
});
