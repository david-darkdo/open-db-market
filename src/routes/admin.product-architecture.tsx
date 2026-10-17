import { createFileRoute } from '@tanstack/react-router';
import { AdminTaxonomy } from '@/components/AdminTaxonomy';
import { AdminHeader } from '@/components/AdminUI';
import { pageHead } from '@/lib/seo';

export const Route = createFileRoute('/admin/product-architecture')({
  head: () => pageHead('Product architecture', 'Manage the product hierarchy and attributes.', { noindex: true }),
  component: () => (
    <main>
      <AdminHeader title="Product Architecture" description="Niche → Category → Subcategory → Product family → Attributes. Items used by listings cannot be deleted; deactivate them instead." />
      <AdminTaxonomy mode="product" />
    </main>
  ),
});
