import { createFileRoute } from '@tanstack/react-router';
import { queryOptions, useQuery } from '@tanstack/react-query';
import { ListingCard } from '@/components/ListingCard';
import { CategoryCarousel } from '@/components/CategoryCarousel';
import { pageHead } from '@/lib/seo';
import { searchListingsFn, getTaxonomyFn } from '@/lib/public.functions';

const feedQuery = (category: string) => queryOptions({
  queryKey: ['public-feed', category],
  queryFn: () => searchListingsFn({ data: { category } }),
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
  validateSearch: (s: Record<string, unknown>) => ({ category: typeof s['category'] === 'string' ? s['category'] : '' }),
  loaderDeps: ({ search }) => ({ category: search.category }),
  loader: async ({ context, deps }) => {
    const [feed, taxonomy] = await Promise.all([
      context.queryClient.ensureQueryData(feedQuery(deps.category)),
      context.queryClient.ensureQueryData(taxonomyQuery),
    ]);
    return { feed, taxonomy };
  },
  pendingComponent: HomeSkeleton,
  errorComponent: HomeError,
  notFoundComponent: () => <p className="p-10 text-center text-muted-foreground">Page not found.</p>,
  head: () => pageHead('Materials. Makers. Possibilities.', 'Discover products and services from independent sellers worldwide on Zitro Market, a global marketplace.'),
  component: Home,
});

function Home() {
  const { category } = Route.useSearch();
  const loaderData = Route.useLoaderData();
  const { data: feedData } = useQuery({ ...feedQuery(category), initialData: loaderData?.feed });
  const { data: taxData } = useQuery({ ...taxonomyQuery, initialData: loaderData?.taxonomy });

  const data = feedData ?? loaderData?.feed ?? { rows: [], total: 0 };
  const tax = taxData ?? loaderData?.taxonomy ?? { niches: [], categories: [], subcategories: [] };

  const niches = Array.isArray(tax?.niches) ? tax.niches : [];
  const categories = Array.isArray(tax?.categories) ? tax.categories : [];
  const rows = Array.isArray(data?.rows) ? data.rows : [];

  const productNiches = new Set(niches.filter(n => n && n.mode === 'product').map(n => n.id));
  const serviceNiches = new Set(niches.filter(n => n && n.mode === 'service').map(n => n.id));
  const productCats = categories.filter(c => c && productNiches.has(c.niche_id)).map(c => ({ name: c.name, slug: c.slug, image_path: c.image_path }));
  const serviceCats = categories.filter(c => c && serviceNiches.has(c.niche_id)).map(c => ({ name: c.name, slug: c.slug, image_path: c.image_path }));
  const link = (slug: string) => ({ to: '/', search: { category: slug === category ? '' : slug } });

  return (
    <main className="mx-auto max-w-6xl px-4 pb-10">
      <div className="pt-2">
        <CategoryCarousel allLabel="All Products" items={productCats} direction="rtl" selected={category} makeLink={link} allLink={{ to: '/', search: { category: '' } }} label="Product categories" />
        <CategoryCarousel allLabel="All Services" items={serviceCats} direction="ltr" makeLink={(slug) => ({ to: '/search', search: { q: '', category: slug, niche: '', city: '', scope: 'services' } })} allLink={{ to: '/search', search: { q: '', category: '', niche: '', city: '', scope: 'services' } }} label="Service categories" />
      </div>
      <section aria-label="Product feed" className="mt-3">
        <div className="grid grid-cols-2 gap-3 md:grid-cols-4">
          {rows.map(l => <ListingCard key={l.slug} l={l} />)}
        </div>
        {!rows.length && (
          <p className="py-16 text-center text-sm text-muted-foreground">
            {category ? 'No published products in this category yet.' : 'No published products yet. Sellers can publish from the seller centre.'}
          </p>
        )}
      </section>
    </main>
  );
}
