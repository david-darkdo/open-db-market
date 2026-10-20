import { createFileRoute } from '@tanstack/react-router';
import { queryOptions, useSuspenseQuery } from '@tanstack/react-query';
import { ListingCard } from '@/components/ListingCard';
import { CategoryCarousel } from '@/components/CategoryCarousel';
import { pageHead } from '@/lib/seo';
import { searchListingsFn, getTaxonomyFn } from '@/lib/public.functions';

const feedQuery = (category: string) => queryOptions({ queryKey: ['public-feed', category], queryFn: () => searchListingsFn({ data: { category } }) });
const taxonomyQuery = queryOptions({ queryKey: ['taxonomy'], queryFn: () => getTaxonomyFn(), staleTime: 5 * 60_000 });

export const Route = createFileRoute('/')({
  validateSearch: (s: Record<string, unknown>) => ({ category: typeof s['category'] === 'string' ? s['category'] : '' }),
  loaderDeps: ({ search }) => ({ category: search.category }),
  loader: ({ context, deps }) => Promise.all([
    context.queryClient.ensureQueryData(feedQuery(deps.category)),
    context.queryClient.ensureQueryData(taxonomyQuery),
  ]),
  errorComponent: () => <p role="alert" className="p-10">Products could not load.</p>,
  notFoundComponent: () => <p>Page not found.</p>,
  head: () => pageHead('Materials. Makers. Possibilities.', 'Discover products and services from independent sellers worldwide on Open Markets, a global marketplace.'),
  component: Home,
});

function Home() {
  const { category } = Route.useSearch();
  const { data } = useSuspenseQuery(feedQuery(category));
  const { data: tax } = useSuspenseQuery(taxonomyQuery);
  const productNiches = new Set(tax.niches.filter(n => n.mode === 'product').map(n => n.id));
  const serviceNiches = new Set(tax.niches.filter(n => n.mode === 'service').map(n => n.id));
  const productCats = tax.categories.filter(c => productNiches.has(c.niche_id)).map(c => ({ name: c.name, slug: c.slug, image_path: c.image_path }));
  const serviceCats = tax.categories.filter(c => serviceNiches.has(c.niche_id)).map(c => ({ name: c.name, slug: c.slug, image_path: c.image_path }));
  const link = (slug: string) => ({ to: '/', search: { category: slug === category ? '' : slug } });

  return (
    <main className="mx-auto max-w-6xl px-4 pb-10">
      <div className="pt-2">
        <CategoryCarousel allLabel="All Products" items={productCats} direction="rtl" selected={category} makeLink={link} allLink={{ to: '/', search: { category: '' } }} label="Product categories" />
        <CategoryCarousel allLabel="All Services" items={serviceCats} direction="ltr" makeLink={(slug) => ({ to: '/search', search: { q: '', category: slug, niche: '', city: '', scope: 'services' } })} allLink={{ to: '/search', search: { q: '', category: '', niche: '', city: '', scope: 'services' } }} label="Service categories" />
      </div>
      <section aria-label="Product feed" className="mt-3">
        <div className="grid grid-cols-2 gap-3 md:grid-cols-4">
          {data.rows.map(l => <ListingCard key={l.slug} l={l} />)}
        </div>
        {!data.rows.length && (
          <p className="py-16 text-center text-sm text-muted-foreground">
            {category ? 'No published products in this category yet.' : 'No published products yet. Sellers can publish from the seller centre.'}
          </p>
        )}
      </section>
    </main>
  );
}
