import { createFileRoute, useNavigate } from '@tanstack/react-router';
import { queryOptions, useQuery } from '@tanstack/react-query';
import { ListingCard } from '@/components/ListingCard';
import { ServiceCard } from '@/components/ServiceCard';
import { CategoryCarousel } from '@/components/CategoryCarousel';
import { pageHead } from '@/lib/seo';
import { searchListingsFn, getTaxonomyFn, getServicesMarketplaceFn } from '@/lib/public.functions';

type FeedMode = 'product' | 'service';

const productFeedQuery = (category: string, sub: string) =>
  queryOptions({
    queryKey: ['public-feed-products', category, sub],
    queryFn: () => searchListingsFn({ data: { category, subcategory: sub } }),
    staleTime: 30_000,
  });

const serviceFeedQuery = (category: string, sub: string) =>
  queryOptions({
    queryKey: ['public-feed-services', category, sub],
    queryFn: () => getServicesMarketplaceFn({ data: { category, subcategory: sub, limit: 32 } }),
    staleTime: 30_000,
  });

const taxonomyQuery = queryOptions({
  queryKey: ['taxonomy'],
  queryFn: () => getTaxonomyFn(),
  staleTime: 5 * 60_000,
});

function HomeSkeleton() {
  return (
    <main className="mx-auto max-w-6xl px-4 pb-10" aria-busy="true" aria-label="Loading marketplace">
      <div className="pt-2 space-y-3">
        <div className="h-16 w-full animate-pulse rounded-lg bg-secondary/50" />
        <div className="h-16 w-full animate-pulse rounded-lg bg-secondary/50" />
      </div>
      <div className="mt-5 grid grid-cols-2 gap-3 md:grid-cols-4">
        {Array.from({ length: 8 }).map((_, i) => (
          <div key={i} className="aspect-square animate-pulse rounded-lg border bg-card/60" />
        ))}
      </div>
    </main>
  );
}

function HomeError({ reset }: { reset: () => void }) {
  return (
    <main className="mx-auto max-w-6xl px-4 py-16 text-center">
      <p className="text-base font-semibold text-foreground">Could not load the marketplace feed.</p>
      <p className="mt-1 text-sm text-muted-foreground">Check your connection and try again.</p>
      <button
        type="button"
        onClick={() => reset()}
        className="mt-4 inline-flex items-center justify-center rounded-md bg-primary px-4 py-2 text-sm font-medium text-primary-foreground transition-colors hover:bg-primary/90"
      >
        Try again
      </button>
    </main>
  );
}

export const Route = createFileRoute('/')({
  validateSearch: (s: Record<string, unknown>) => ({
    mode: (s['mode'] === 'service' ? 'service' : 'product') as FeedMode,
    category: typeof s['category'] === 'string' ? s['category'] : '',
    sub: typeof s['sub'] === 'string' ? s['sub'] : '',
  }),
  loaderDeps: ({ search }) => ({
    mode: search.mode,
    category: search.category,
    sub: search.sub,
  }),
  loader: async ({ context, deps }) => {
    const taxonomy = await context.queryClient.ensureQueryData(taxonomyQuery);
    if (deps.mode === 'service') {
      const services = await context.queryClient.ensureQueryData(serviceFeedQuery(deps.category, deps.sub));
      return { taxonomy, mode: deps.mode, services, products: { rows: [], total: 0 } };
    }
    const products = await context.queryClient.ensureQueryData(productFeedQuery(deps.category, deps.sub));
    return { taxonomy, mode: deps.mode, products, services: { items: [], total: 0 } };
  },
  pendingComponent: HomeSkeleton,
  errorComponent: HomeError,
  notFoundComponent: () => <p className="p-10 text-center text-muted-foreground">Page not found.</p>,
  head: () => pageHead('Materials. Makers. Possibilities.', 'Discover products and services from independent sellers worldwide on Zitro Market, a global marketplace.'),
  component: Home,
});

function Home() {
  const { mode, category, sub } = Route.useSearch();
  const loaderData = Route.useLoaderData();
  const navigate = useNavigate();

  const { data: taxData } = useQuery({ ...taxonomyQuery, initialData: loaderData?.taxonomy });
  const { data: productData } = useQuery({
    ...productFeedQuery(category, sub),
    enabled: mode === 'product',
    initialData: mode === 'product' ? loaderData?.products : undefined,
  });
  const { data: serviceData } = useQuery({
    ...serviceFeedQuery(category, sub),
    enabled: mode === 'service',
    initialData: mode === 'service' ? loaderData?.services : undefined,
  });

  const tax = taxData ?? loaderData?.taxonomy ?? { niches: [], categories: [], subcategories: [] };
  const niches = Array.isArray(tax?.niches) ? tax.niches : [];
  const categories = Array.isArray(tax?.categories) ? tax.categories : [];
  const subcategories = Array.isArray(tax?.subcategories) ? tax.subcategories : [];

  const productNiches = new Set(niches.filter((n) => n && n.mode === 'product').map((n) => n.id));
  const serviceNiches = new Set(niches.filter((n) => n && n.mode === 'service').map((n) => n.id));

  const productCats = categories
    .filter((c) => c && productNiches.has(c.niche_id))
    .map((c) => ({ name: c.name, slug: c.slug, image_path: c.image_path }));

  const serviceCats = categories
    .filter((c) => c && serviceNiches.has(c.niche_id))
    .map((c) => ({ name: c.name, slug: c.slug, image_path: c.image_path }));

  // Resolved active category and children subcategories
  const activeCategoryObj = category ? categories.find((c) => c.slug === category) : null;
  const activeSubcategories = activeCategoryObj
    ? subcategories.filter((s) => s.category_id === activeCategoryObj.id)
    : [];

  const productRows = Array.isArray(productData?.rows) ? productData.rows : [];
  const serviceItems = Array.isArray(serviceData?.items) ? serviceData.items : [];

  // Predictable state transition handlers
  const handleProductCategorySelect = (catSlug: string) => {
    const isSame = mode === 'product' && category === catSlug;
    void navigate({
      to: '/',
      search: {
        mode: 'product',
        category: isSame ? '' : catSlug,
        sub: '',
      },
    });
  };

  const handleServiceCategorySelect = (catSlug: string) => {
    const isSame = mode === 'service' && category === catSlug;
    void navigate({
      to: '/',
      search: {
        mode: 'service',
        category: isSame ? '' : catSlug,
        sub: '',
      },
    });
  };

  const handleSubcategorySelect = (subSlug: string) => {
    const isSame = sub === subSlug;
    void navigate({
      to: '/',
      search: {
        mode,
        category,
        sub: isSame ? '' : subSlug,
      },
    });
  };

  return (
    <main className="mx-auto max-w-6xl px-4 pb-12">
      {/* Moving Category Navigation Sections */}
      <div className="pt-2 space-y-1">
        {/* Product categories marquee: Right-to-Left (rtl) */}
        <CategoryCarousel
          allLabel="All Products"
          items={productCats}
          direction="rtl"
          selected={mode === 'product' ? category : undefined}
          makeLink={(catSlug) => ({
            to: '/',
            search: {
              mode: 'product',
              category: mode === 'product' && category === catSlug ? '' : catSlug,
              sub: '',
            },
          })}
          allLink={{
            to: '/',
            search: { mode: 'product', category: '', sub: '' },
          }}
          label="Product categories"
        />

        {/* Service categories marquee: Left-to-Right (ltr) */}
        <CategoryCarousel
          allLabel="All Services"
          items={serviceCats}
          direction="ltr"
          selected={mode === 'service' ? category : undefined}
          makeLink={(catSlug) => ({
            to: '/',
            search: {
              mode: 'service',
              category: mode === 'service' && category === catSlug ? '' : catSlug,
              sub: '',
            },
          })}
          allLink={{
            to: '/',
            search: { mode: 'service', category: '', sub: '' },
          }}
          label="Service categories"
        />
      </div>

      {/* Subcategory Row: Only displayed when a parent category is selected */}
      {activeCategoryObj && (
        <nav aria-label="Subcategories" className="my-4 flex items-center gap-2 overflow-x-auto pb-1 scrollbar-none">
          <button
            type="button"
            onClick={() => handleSubcategorySelect('')}
            className={`shrink-0 rounded-full px-3.5 py-1 text-xs font-semibold transition ${
              !sub
                ? 'bg-primary text-primary-foreground shadow-xs'
                : 'border bg-card text-muted-foreground hover:bg-secondary hover:text-foreground'
            }`}
          >
            All {activeCategoryObj.name}
          </button>
          {activeSubcategories.map((s) => (
            <button
              key={s.id}
              type="button"
              onClick={() => handleSubcategorySelect(s.slug)}
              className={`shrink-0 rounded-full px-3.5 py-1 text-xs font-semibold transition ${
                sub === s.slug
                  ? 'bg-primary text-primary-foreground shadow-xs'
                  : 'border bg-card text-muted-foreground hover:bg-secondary hover:text-foreground'
              }`}
            >
              {s.name}
            </button>
          ))}
        </nav>
      )}

      {/* In-Place Marketplace Feed */}
      <section aria-label="Marketplace feed" className="mt-4">
        {mode === 'product' ? (
          <>
            <div className="grid grid-cols-2 gap-3 md:grid-cols-4">
              {productRows.map((l: any) => (
                <ListingCard key={l.slug} l={l} />
              ))}
            </div>
            {!productRows.length && (
              <p className="py-16 text-center text-sm text-muted-foreground">
                {category
                  ? 'No published products in this selection yet.'
                  : 'No published products yet. Verified sellers can publish products from the seller studio.'}
              </p>
            )}
          </>
        ) : (
          <>
            <div className="grid grid-cols-2 gap-3 md:grid-cols-4">
              {serviceItems.map((s: any) => {
                const primaryMedia = s.service_media?.[0]?.media;
                const store = s.store;
                const seller = s.seller;
                return (
                  <ServiceCard
                    key={s.id}
                    s={{
                      id: s.id,
                      slug: s.slug,
                      title: s.title,
                      description: s.description,
                      amount: s.amount,
                      currency_code: s.currency_code,
                      price_unit: s.price_unit,
                      is_starting_price: s.is_starting_price,
                      city: s.city,
                      state: s.state,
                      primary_media_path: primaryMedia?.storage_path ?? null,
                      primary_media_kind: primaryMedia?.kind ?? 'image',
                      category_name: s.category?.name ?? null,
                      seller_id: s.seller_id,
                      seller_name: store?.display_name ?? null,
                      seller_slug: store?.slug ?? null,
                      seller_avatar_path: store?.avatar?.storage_path ?? null,
                      seller_verified: seller?.is_verified ?? null,
                      seller_whatsapp: seller?.whatsapp_e164 ?? null,
                    }}
                  />
                );
              })}
            </div>
            {!serviceItems.length && (
              <p className="py-16 text-center text-sm text-muted-foreground">
                {category
                  ? 'No published services in this discipline yet.'
                  : 'No published services yet. Trade professionals can publish offerings from the seller studio.'}
              </p>
            )}
          </>
        )}
      </section>
    </main>
  );
}
