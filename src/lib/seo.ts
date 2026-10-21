export function pageHead(title: string, description: string, opts: { noindex?: boolean; type?: string } = {}) {
  const meta: Array<Record<string, string>> = [
    { title: `${title} | Zitro Market` },
    { name: 'description', content: description },
    { property: 'og:title', content: `${title} | Zitro Market` },
    { property: 'og:description', content: description },
    { property: 'og:type', content: opts.type ?? 'website' },
    { property: 'og:image', content: '/icon-512.png' },
    { name: 'twitter:card', content: 'summary_large_image' },
    { name: 'twitter:image', content: '/icon-512.png' },
  ];
  if (opts.noindex) meta.push({ name: 'robots', content: 'noindex, nofollow' });
  return { meta };
}
