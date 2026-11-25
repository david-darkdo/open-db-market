import { createFileRoute, Link, useNavigate } from '@tanstack/react-router';
import { useState } from 'react';
import { AlertCircle, BarChart3, BadgeCheck, CheckCircle2, Circle, Gift, Layers, Pencil, Store } from 'lucide-react';
import { useAuth } from '@/lib/auth';
import { useMySeller } from '@/lib/seller';
import { evaluateBusinessProfileCompletion } from '@/lib/format';
import { Button } from '@/components/ui/button';
import { ProductStudio } from '@/components/ProductSeller';
import { ServiceStudio } from '@/components/ServiceStudio';
import { SellerOnboarding } from '@/components/SellerOnboarding';
import { SellerAnalyticsDashboard } from '@/components/SellerAnalyticsDashboard';
import { SellerVerificationPanel } from '@/components/SellerVerificationPanel';
import { ShowroomProfileEditor } from '@/components/ShowroomProfileEditor';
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
  const [editingProfile, setEditingProfile] = useState(false);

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

  const profileEvaluation = evaluateBusinessProfileCompletion(seller.store, seller);
  const statusStyles = {
    complete: 'border-emerald-500/30 bg-emerald-500/10 text-emerald-700 dark:text-emerald-300',
    needs_attention: 'border-amber-500/30 bg-amber-500/10 text-amber-700 dark:text-amber-300',
    incomplete: 'border-destructive/30 bg-destructive/10 text-destructive',
  }[profileEvaluation.status];
  const isDirectProductCreation = activeTab === 'studio' && seller.mode === 'product' && Boolean(intent.new || intent.listing);

  return (
    <main className={`mx-auto min-h-[65vh] max-w-5xl px-4 ${isDirectProductCreation ? 'py-4' : 'py-8'}`}>
      {!isDirectProductCreation && (
        <>
          {/* Seller Centre Navigation Bar */}
          <div className="mb-5 flex flex-wrap items-center justify-between gap-3 border-b pb-4">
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

            <div className="flex flex-wrap items-center gap-2">
              <Button asChild variant="outline" size="sm">
                <Link to="/referrals">
                  <Gift className="size-3.5 text-primary" />
                  <span>Onboarding & Referrals</span>
                </Link>
              </Button>
              {seller.store?.slug && (
                <Button asChild variant="outline" size="sm">
                  <Link to="/s/$slug" params={{ slug: seller.store.slug }}>
                    <Store className="size-3.5" />
                    <span>View Public Showroom</span>
                  </Link>
                </Button>
              )}
            </div>
          </div>

          {/* Private Business Profile Status & Completion Panel (Seller Centre only, never shown publicly) */}
          <section
            aria-label="Business Profile status"
            className="mb-6 rounded-2xl border bg-card p-4 shadow-xs"
          >
            <div className="flex flex-wrap items-start justify-between gap-3">
              <div>
                <div className="flex flex-wrap items-center gap-2">
                  <span className="text-xs font-bold uppercase tracking-wider text-muted-foreground">
                    Business Profile
                  </span>
                  <span
                    className={`inline-flex items-center gap-1.5 rounded-full border px-2.5 py-0.5 text-xs font-semibold ${statusStyles}`}
                  >
                    {profileEvaluation.status === 'complete' ? (
                      <CheckCircle2 className="size-3.5" />
                    ) : (
                      <AlertCircle className="size-3.5" />
                    )}
                    <span>{profileEvaluation.statusLabel}</span>
                  </span>
                  <span className="text-xs text-muted-foreground">
                    ({profileEvaluation.completedCount}/{profileEvaluation.totalCount} items complete)
                  </span>
                </div>
                <p className="mt-1 text-xs text-muted-foreground">
                  {profileEvaluation.status === 'complete'
                    ? 'Your showroom identity, category, location, contact details, and visual branding are complete.'
                    : 'Complete all profile fields to strengthen buyer confidence and prepare your business for verification.'}
                </p>
              </div>

              {seller.store?.slug && (
                <Button
                  type="button"
                  size="sm"
                  variant={profileEvaluation.status === 'complete' ? 'outline' : 'default'}
                  onClick={() => setEditingProfile((prev) => !prev)}
                >
                  <Pencil className="size-3.5" />
                  <span>
                    {editingProfile
                      ? 'Close Profile Editor'
                      : profileEvaluation.status === 'complete'
                        ? 'Review Business Profile'
                        : 'Complete Business Profile'}
                  </span>
                </Button>
              )}
            </div>

            {/* Field-by-field completion checklist */}
            <div className="mt-3 grid grid-cols-2 gap-1.5 border-t pt-3 sm:grid-cols-4 md:grid-cols-7">
              {profileEvaluation.items.map((item) => (
                <div
                  key={item.key}
                  className={`flex items-center gap-1.5 rounded-lg border px-2.5 py-1.5 text-[11px] font-medium ${
                    item.completed
                      ? 'border-emerald-500/20 bg-emerald-500/5 text-foreground'
                      : 'border-amber-500/25 bg-amber-500/5 text-muted-foreground'
                  }`}
                >
                  {item.completed ? (
                    <CheckCircle2 className="size-3.5 shrink-0 text-emerald-600" />
                  ) : (
                    <Circle className="size-3.5 shrink-0 text-amber-500" />
                  )}
                  <span className="truncate" title={item.label}>
                    {item.label}
                  </span>
                </div>
              ))}
            </div>

            {editingProfile && seller.store?.slug && (
              <div className="mt-4 border-t pt-4">
                <ShowroomProfileEditor
                  sellerId={seller.id}
                  slug={seller.store.slug}
                  onDone={() => {
                    setEditingProfile(false);
                    void qc.invalidateQueries({ queryKey: ['my-seller'] });
                  }}
                />
              </div>
            )}
          </section>
        </>
      )}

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
