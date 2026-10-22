import { createFileRoute, Link } from '@tanstack/react-router';
import { Store } from 'lucide-react';
import { useAuth } from '@/lib/auth';
import { useMySeller } from '@/lib/seller';
import { Button } from '@/components/ui/button';
import { ProductStudio } from '@/components/ProductSeller';
import { ServiceStudio } from '@/components/ServiceStudio';
import { SellerOnboarding } from '@/components/SellerOnboarding';
import { useQueryClient } from '@tanstack/react-query';

export const Route = createFileRoute('/_authenticated/sell/')({
  validateSearch: (s: Record<string, unknown>): { new?: boolean; listing?: string } => ({
    new: s['new'] === true || s['new'] === 'true',
    listing: typeof s['listing'] === 'string' ? s['listing'] : '',
  }),
  head: () => ({
    meta: [
      { title: 'Seller centre | Zitro Market' },
      { name: 'description', content: 'Manage your Zitro Market showroom.' },
      { property: 'og:title', content: 'Seller centre | Zitro Market' },
      { property: 'og:description', content: 'Manage your Zitro Market showroom.' },
      { property: 'og:type', content: 'website' },
      { name: 'twitter:card', content: 'summary' },
      { name: 'robots', content: 'noindex' },
    ],
  }),
  component: SellerCentre,
});

function SellerCentre() {
  const intent = Route.useSearch();
  const { user } = useAuth();
  const qc = useQueryClient();
  const { data: seller, isLoading } = useMySeller(user?.id);

  if (isLoading) {
    return (
      <main className="mx-auto min-h-[65vh] max-w-5xl px-5 py-12">
        <p className="text-sm text-muted-foreground">Loading…</p>
      </main>
    );
  }

  if (!seller) {
    return (
      <main className="mx-auto min-h-[65vh] max-w-5xl px-5 py-12">
        <Store className="mb-4 size-10 text-primary" />
        <h1 className="text-3xl font-bold">Seller centre</h1>
        <SellerOnboarding onDone={() => { qc.invalidateQueries({ queryKey: ['my-seller'] }); }} />
      </main>
    );
  }

  return (
    <main className="mx-auto min-h-[65vh] max-w-5xl px-4 py-8">
      {seller.mode === 'product' ? (
        <ProductStudio seller={seller} initialNew={intent.new ?? false} listingId={intent.listing ?? ''} />
      ) : (
        <>
          <div className="mb-6">
            <h1 className="text-2xl font-bold">{seller.store?.display_name}</h1>
            <p className="text-xs font-semibold uppercase text-muted-foreground">Service Studio</p>
          </div>
          <ServiceStudio seller={seller} initialNew={intent.new ?? false} />
          <Button asChild variant="outline" className="mt-8">
            <Link to="/search" search={{ q: '', category: '', niche: '', city: '', scope: 'all' }}>
              Explore products
            </Link>
          </Button>
        </>
      )}
    </main>
  );
}
