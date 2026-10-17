import { createFileRoute } from '@tanstack/react-router';
import { AdminListings } from '@/components/AdminListings';
import { AdminHeader } from '@/components/AdminUI';
import { pageHead } from '@/lib/seo';

export const Route = createFileRoute('/admin/product-listings')({
  head: () => pageHead('Product listings', 'Inspect and moderate product listings.', { noindex: true }),
  component: () => (
    <main>
      <AdminHeader title="Product Listings" description="Search, inspect and moderate every product. Each action is recorded in the audit log." />
      <AdminListings kind="listing" />
    </main>
  ),
});
