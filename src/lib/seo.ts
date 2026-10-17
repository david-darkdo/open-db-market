export function pageHead(title: string, description: string, opts: { noindex?: boolean; type?: string } = {}) {
  const meta: Array<Record<string, string>> = [
    { title: `${title} | Open Markets` },
    { name: 'description', content: description },
    { property: 'og:title', content: `${title} | Open Markets` },
    { property: 'og:description', content: description },
    { property: 'og:type', content: opts.type ?? 'website' },
    { name: 'twitter:card', content: 'summary_large_image' },
  ];
  if (opts.noindex) meta.push({ name: 'robots', content: 'noindex, nofollow' });
  return { meta };
}
