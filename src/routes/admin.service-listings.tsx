import { createFileRoute } from '@tanstack/react-router';
import { AdminListings } from '@/components/AdminListings';
import { AdminHeader } from '@/components/AdminUI';
import { pageHead } from '@/lib/seo';

export const Route = createFileRoute('/admin/service-listings')({
  head: () => pageHead('Service listings', 'Inspect and moderate service listings.', { noindex: true }),
  component: () => (
    <main>
      <AdminHeader title="Service Listings" description="Search, inspect and moderate every service. Each action is recorded in the audit log." />
      <AdminListings kind="service" />
    </main>
  ),
});
