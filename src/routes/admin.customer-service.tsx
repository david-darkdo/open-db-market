import { createFileRoute } from '@tanstack/react-router';
import { AdminHeader } from '@/components/AdminUI';
import { CustomerServiceAssignments } from '@/components/admin/CustomerServiceAssignments';
import { pageHead } from '@/lib/seo';

export const Route = createFileRoute('/admin/customer-service')({
  head: () =>
    pageHead(
      'Customer Service Command Center',
      'Assign Customer Service representatives, configure geographical coverage, inspect representative dossiers, and monitor department performance.',
      { noindex: true }
    ),
  component: AdminCustomerServicePage,
});

function AdminCustomerServicePage() {
  return (
    <main className="space-y-6">
      <AdminHeader
        title="Customer Service Command Center"
        description="Assign registered users to Customer Service, define country, region and city coverage, inspect representative operational dossiers, and govern department performance."
      />
      <CustomerServiceAssignments />
    </main>
  );
}
