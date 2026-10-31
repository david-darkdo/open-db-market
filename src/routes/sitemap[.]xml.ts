import { createFileRoute } from '@tanstack/react-router';
import {
  buildSitemapIndexEntriesFromInventory,
  buildSitemapIndexXml,
  loadEligibleSitemapInventory,
  xmlResponse,
} from '@/lib/sitemap.server';

export const Route = createFileRoute('/sitemap.xml')({
  server: {
    handlers: {
      GET: async () => {
        try {
          const inventory = await loadEligibleSitemapInventory();
          const indexEntries = buildSitemapIndexEntriesFromInventory(inventory);
          return xmlResponse(buildSitemapIndexXml(indexEntries));
        } catch (err) {
          console.error('Failed to generate sitemap index:', err);
          return new Response('Database error generating sitemap index. Please try again later.', {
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
