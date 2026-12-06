import { createFileRoute } from '@tanstack/react-router';
import {
  SITEMAP_SHARD_SIZE,
  buildUrlsetXml,
  loadEligibleSitemapInventory,
  parseSitemapPartitionName,
  xmlResponse,
} from '@/lib/sitemap.server';

export const Route = createFileRoute('/sitemaps/$name')({
  server: {
    handlers: {
      GET: async ({ params }) => {
        const spec = parseSitemapPartitionName(params.name);
        if (!spec) {
          return new Response('Sitemap partition not found', {
            status: 404,
            headers: { 'Content-Type': 'text/plain; charset=utf-8' },
          });
        }

        try {
          const inventory = await loadEligibleSitemapInventory();

          if (spec.kind === 'static') {
            return xmlResponse(buildUrlsetXml(inventory.staticEntries));
          }

          if (spec.kind === 'categories') {
            return xmlResponse(buildUrlsetXml(inventory.categoryEntries));
          }

          const familyEntries =
            spec.kind === 'products'
              ? inventory.productEntries
              : spec.kind === 'showrooms'
                ? inventory.showroomEntries
                : spec.kind === 'services'
                  ? inventory.serviceEntries
                  : (inventory.locationEntries ?? []);

          const maxShard = Math.ceil(familyEntries.length / SITEMAP_SHARD_SIZE);
          if (maxShard === 0 || spec.shard > maxShard) {
            return new Response('Sitemap shard not found or out of range', {
              status: 404,
              headers: { 'Content-Type': 'text/plain; charset=utf-8' },
            });
          }

          const start = (spec.shard - 1) * SITEMAP_SHARD_SIZE;
          const slice = familyEntries.slice(start, start + SITEMAP_SHARD_SIZE);
          return xmlResponse(buildUrlsetXml(slice));
        } catch (err) {
          console.error(`Failed to generate sitemap partition ${params.name}:`, err);
          return new Response('Database error generating sitemap partition. Please try again later.', {
            status: 503,
            headers: {
              'Content-Type': 'text/plain; charset=utf-8',
              'Retry-After': '120',
            },
          });
        }
      },
    },
  },
});
