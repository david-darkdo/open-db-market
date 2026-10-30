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
        const inventory = await loadEligibleSitemapInventory();
        const indexEntries = buildSitemapIndexEntriesFromInventory(inventory);
        return xmlResponse(buildSitemapIndexXml(indexEntries));
      },
    },
  },
});
