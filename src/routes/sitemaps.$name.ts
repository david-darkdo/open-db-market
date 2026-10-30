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
              : inventory.serviceEntries;

        const maxShard = Math.max(1, Math.ceil(familyEntries.length / SITEMAP_SHARD_SIZE));
        if (spec.shard > maxShard) {
          return new Response('Sitemap shard out of range', {
            status: 404,
            headers: { 'Content-Type': 'text/plain; charset=utf-8' },
          });
        }

        const start = (spec.shard - 1) * SITEMAP_SHARD_SIZE;
        const slice = familyEntries.slice(start, start + SITEMAP_SHARD_SIZE);
        return xmlResponse(buildUrlsetXml(slice));
      },
    },
  },
});
