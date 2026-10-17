import { createFileRoute } from '@tanstack/react-router';
import { AdminTaxonomy } from '@/components/AdminTaxonomy';
import { AdminHeader } from '@/components/AdminUI';
import { pageHead } from '@/lib/seo';

export const Route = createFileRoute('/admin/service-architecture')({
  head: () => pageHead('Service architecture', 'Manage the service hierarchy and service fields.', { noindex: true }),
  component: () => (
    <main>
      <AdminHeader title="Service Architecture" description="Service niche → Service category → Service type → Service attributes. Kept separate from the product vertical." />
      <AdminTaxonomy mode="service" />
    </main>
  ),
});
