import { createFileRoute, Link, useNavigate } from '@tanstack/react-router';
import { BarChart3, BadgeCheck, Layers, Store } from 'lucide-react';
import { useAuth } from '@/lib/auth';
import { useMySeller } from '@/lib/seller';
import { Button } from '@/components/ui/button';
import { ProductStudio } from '@/components/ProductSeller';
import { ServiceStudio } from '@/components/ServiceStudio';
import { SellerOnboarding } from '@/components/SellerOnboarding';
import { SellerAnalyticsDashboard } from '@/components/SellerAnalyticsDashboard';
import { SellerVerificationPanel } from '@/components/SellerVerificationPanel';
import { useQueryClient } from '@tanstack/react-query';

export type SellerTab = 'studio' | 'analytics' | 'verification';

export const Route = createFileRoute('/_authenticated/sell/')({
  validateSearch: (s: Record<string, unknown>): { new?: boolean; listing?: string; tab?: SellerTab } => ({
    new: s['new'] === true || s['new'] === 'true',
    listing: typeof s['listing'] === 'string' ? s['listing'] : '',
    tab:
      s['tab'] === 'analytics' || s['tab'] === 'verification'
        ? (s['tab'] as SellerTab)
        : 'studio',
  }),
  head: () => ({
    meta: [
      { title: 'Seller centre | Zitro Market' },
      { name: 'description', content: 'Manage your Zitro Market showroom, products, services, and business performance.' },
      { property: 'og:title', content: 'Seller centre | Zitro Market' },
      { property: 'og:description', content: 'Manage your Zitro Market showroom, products, services, and business performance.' },
      { property: 'og:type', content: 'website' },
      { name: 'twitter:card', content: 'summary' },
      { name: 'robots', content: 'noindex' },
    ],
  }),
  component: SellerCentre,
});

function SellerCentre() {
  const intent = Route.useSearch();
  const navigate = useNavigate();
  const { user } = useAuth();
  const qc = useQueryClient();
  const { data: seller, isLoading } = useMySeller(user?.id);

  const activeTab: SellerTab = intent.tab ?? 'studio';

  const setTab = (tab: SellerTab) => {
    void navigate({
      to: '/sell',
      search: (prev: any) => ({
        ...prev,
        tab: tab === 'studio' ? undefined : tab,
      }),
    });
  };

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
      {/* Seller Centre Navigation Bar */}
      <div className="mb-6 flex flex-wrap items-center justify-between gap-3 border-b pb-4">
        <div className="flex flex-wrap items-center gap-2">
          <button
            type="button"
            onClick={() => setTab('studio')}
            className={`inline-flex items-center gap-1.5 rounded-full px-4 py-2 text-xs font-semibold transition ${
              activeTab === 'studio'
                ? 'bg-primary text-primary-foreground shadow-xs'
                : 'bg-secondary text-muted-foreground hover:text-foreground'
            }`}
          >
            <Layers className="size-3.5" />
            <span>{seller.mode === 'product' ? 'Product Studio' : 'Service Studio'}</span>
          </button>

          <button
            type="button"
            onClick={() => setTab('analytics')}
            className={`inline-flex items-center gap-1.5 rounded-full px-4 py-2 text-xs font-semibold transition ${
              activeTab === 'analytics'
                ? 'bg-primary text-primary-foreground shadow-xs'
                : 'bg-secondary text-muted-foreground hover:text-foreground'
            }`}
          >
            <BarChart3 className="size-3.5" />
            <span>Business Performance</span>
          </button>

          <button
            type="button"
            onClick={() => setTab('verification')}
            className={`inline-flex items-center gap-1.5 rounded-full px-4 py-2 text-xs font-semibold transition ${
              activeTab === 'verification'
                ? 'bg-primary text-primary-foreground shadow-xs'
                : 'bg-secondary text-muted-foreground hover:text-foreground'
            }`}
          >
            <BadgeCheck className="size-3.5" />
            <span>Verification {seller.is_verified ? '(Verified)' : ''}</span>
          </button>
        </div>

        {seller.store?.slug && (
          <Button asChild variant="outline" size="sm">
            <Link to="/s/$slug" params={{ slug: seller.store.slug }}>
              <Store className="size-3.5" />
              <span>View Public Showroom</span>
            </Link>
          </Button>
        )}
      </div>

      {activeTab === 'analytics' && (
        <SellerAnalyticsDashboard
          sellerId={seller.id}
          mode={seller.mode}
          storeSlug={seller.store?.slug}
        />
      )}

      {activeTab === 'verification' && (
        <SellerVerificationPanel
          sellerId={seller.id}
          isVerified={Boolean(seller.is_verified)}
        />
      )}

      {activeTab === 'studio' && (
        <>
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
        </>
      )}
    </main>
  );
}
