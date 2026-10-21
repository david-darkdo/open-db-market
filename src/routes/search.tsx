import { createFileRoute, Link, useNavigate } from '@tanstack/react-router';
import { queryOptions, useSuspenseQuery } from '@tanstack/react-query';
import { ListingCard } from '@/components/ListingCard';
import { useInfiniteQuery } from '@tanstack/react-query';
import type { SearchInput } from '@/lib/public.functions';
import { CategoryCarousel } from '@/components/CategoryCarousel';
import { searchListingsFn, getTaxonomyFn, searchSellersFn, searchDirectoryFn } from '@/lib/public.functions';
import { pageHead } from '@/lib/seo';
import { Search } from 'lucide-react';
import { Button } from '@/components/ui/button';
import { useState } from 'react';

type Scope = 'all' | 'products' | 'services' | 'sellers';
const SCOPES: { id: Scope; label: string }[] = [
  { id: 'all', label: 'All' },
  { id: 'products', label: 'Products' },
  { id: 'services', label: 'Services' },
  { id: 'sellers', label: 'Sellers' },
];

const searchQuery = (q: string, category: string, scope: Scope, niche: string, city: string) => queryOptions({
  queryKey: ['public-search', q, category, scope, niche, city],
  queryFn: () => searchListingsFn({ data: { q, category, niche, city, ...(scope === 'services' ? { kind: 'service' as const } : scope === 'products' ? { kind: 'product' as const } : {}) } }),
});
const sellersQuery = (q: string) => queryOptions({ queryKey: ['public-sellers', q], queryFn: () => searchSellersFn({ data: { q } }) });
const directoryQuery = (q:string,category:string,niche:string,city:string) => queryOptions({queryKey:['service-search',q,category,niche,city],queryFn:()=>searchDirectoryFn({data:{q,kind:'service',category,niche,city}})});
const taxonomyQuery = queryOptions({ queryKey: ['taxonomy'], queryFn: () => getTaxonomyFn(), staleTime: 5 * 60_000 });

export const Route = createFileRoute('/search')({
  validateSearch: (s: Record<string, unknown>) => ({
    q: typeof s['q'] === 'string' ? s['q'] : '',
    category: typeof s['category'] === 'string' ? s['category'] : '',
    niche: typeof s['niche'] === 'string' ? s['niche'] : '',
    city: typeof s['city'] === 'string' ? s['city'] : '',
    scope: (['all', 'products', 'services', 'sellers'] as const).includes(s['scope'] as Scope) ? (s['scope'] as Scope) : 'all',
  }),
  loaderDeps: ({ search }) => search,
  loader: ({ context, deps }) => Promise.all([
    context.queryClient.ensureQueryData(searchQuery(deps.q, deps.category, deps.scope, deps.niche, deps.city)),
    context.queryClient.ensureQueryData(taxonomyQuery),
    context.queryClient.ensureQueryData(directoryQuery(deps.q,deps.category,deps.niche,deps.city)),
    deps.scope === 'sellers' || deps.scope === 'all' ? context.queryClient.ensureQueryData(sellersQuery(deps.q)) : Promise.resolve(),
  ]),
  head: () => pageHead('Search', 'Search products, services and sellers on Zitro Market.'),
  errorComponent: () => <p role="alert" className="p-10">Search could not load.</p>,
  notFoundComponent: () => <p>Search unavailable.</p>,
  component: SearchPage,
});

function SearchPage() {
  const { q, category, scope, niche, city } = Route.useSearch();
  const navigate = useNavigate({ from: '/search' });
  const [draft, setDraft] = useState(q);
  const { data } = useSuspenseQuery(searchQuery(q, category, scope, niche, city));
  const { data: services } = useSuspenseQuery(directoryQuery(q,category,niche,city));
  const { data: tax } = useSuspenseQuery(taxonomyQuery);
  const showSellers = scope === 'sellers' || (scope === 'all' && q);
  const niches = Array.isArray(tax?.niches) ? tax.niches : [];
  const categories = Array.isArray(tax?.categories) ? tax.categories : [];
  const productCats = categories.filter(c => niches.some(n => n.id === c.niche_id && n.mode === 'product')).map(c => ({ name: c.name, slug: c.slug, image_path: c.image_path }));
  const set = (patch: Partial<{ q: string; category: string; scope: Scope; niche: string; city: string }>) => navigate({ search: (prev) => ({ ...prev, ...patch }) });
  const activeNiche = niches.find(n => n.slug === niche);

  return (
    <main className="mx-auto min-h-[70vh] max-w-6xl px-4 pb-10">
      <form
        className="py-3"
        role="search"
        onSubmit={(e) => { e.preventDefault(); set({ q: draft.trim() }); }}
      >
        <div className="flex items-center gap-2 rounded-full border bg-card px-4 py-2.5">
          <Search className="size-4 shrink-0 text-muted-foreground" />
          <input
            value={draft}
            onChange={(e) => setDraft(e.target.value)}
            placeholder="Search products, services, or sellers..."
            aria-label="Search"
            className="w-full bg-transparent text-sm outline-none placeholder:text-muted-foreground"
          />
        </div>
      </form>
      <div className="flex gap-2 overflow-x-auto pb-2" role="tablist" aria-label="Search scope">
        {SCOPES.map(s => (
          <Button variant="ghost"
            key={s.id}
            role="tab"
            aria-selected={scope === s.id}
            onClick={() => set({ scope: s.id })}
            className={`shrink-0 rounded-full px-4 py-1.5 text-xs font-semibold ${scope === s.id ? 'bg-primary text-primary-foreground' : 'bg-card text-muted-foreground'}`}
          >
            {s.label}
          </Button>
        ))}
      </div>
      <CategoryCarousel
        allLabel="All Products"
        items={productCats}
        direction="rtl"
        selected={category}
        makeLink={(slug) => ({ to: '/search', search: { q, category: slug === category ? '' : slug, scope } })}
        allLink={{ to: '/search', search: { q, category: '', scope } }}
        label="Product categories"
      />
      {(activeNiche || city) && (
        <div className="flex flex-wrap items-center gap-2 pt-1 text-xs">
          {activeNiche && <Button variant="ghost" type="button" onClick={() => set({ niche: '' })} className="rounded-full bg-accent px-3 py-1 font-semibold text-accent-foreground">Niche: {activeNiche.name} ✕</Button>}
          {city && <Button variant="ghost" type="button" onClick={() => set({ city: '' })} className="rounded-full bg-accent px-3 py-1 font-semibold text-accent-foreground">Location: {city} ✕</Button>}
        </div>
      )}
      <p className="my-3 text-xs text-muted-foreground" aria-live="polite">{scope === 'services' ? services.length : data.total + (scope === 'all' ? services.length : 0)} result{data.total === 1 ? '' : 's'}</p>
      {scope !== 'sellers' && scope !== 'services' && (
        <div className="grid grid-cols-2 gap-3 md:grid-cols-4">
          {data.rows.map(l => <ListingCard key={l.slug} l={l} />)}
          {data.total > data.rows.length && <MoreResults input={{ q, category, niche, city, kind: 'product' as const }} total={data.total} />}
        </div>
      )}
      {scope !== 'sellers' && scope !== 'services' && !data.rows.length && !services.length && <p className="py-12 text-center text-sm text-muted-foreground">No published results match this search.</p>}
      {(scope === 'services' || scope === 'all') && <section aria-label="Services" className="mt-5 space-y-3">{services.map(s=><Link key={s.id} to="/s/$slug" params={{slug:s.seller_slug}} className="block border-b py-3"><h2 className="font-semibold">{s.title}</h2><p className="line-clamp-2 text-sm text-muted-foreground">{s.description}</p><p className="text-xs text-primary">{[s.city,s.state].filter(Boolean).join(', ')}</p></Link>)}{scope==='services' && !services.length && <p className="py-10 text-center text-muted-foreground">No published services match this search.</p>}</section>}
      {showSellers && <SellerResults q={q} />}
    </main>
  );
}

function SellerResults({ q }: { q: string }) {
  const { data } = useSuspenseQuery(sellersQuery(q));
  if (!data.length) return <p className="py-8 text-center text-sm text-muted-foreground">No sellers match this search.</p>;
  return (
    <section aria-label="Sellers" className="mt-6 space-y-2">
      <h2 className="text-sm font-bold">Sellers</h2>
      {data.map(s => (
        <Link key={s.slug} to="/s/$slug" params={{ slug: s.slug }} className="flex items-center gap-3 rounded-lg border bg-card p-3">
          <span className="grid size-10 shrink-0 place-items-center rounded-full bg-secondary font-display text-sm font-bold text-primary">{s.display_name.slice(0, 2).toUpperCase()}</span>
          <span className="min-w-0">
            <span className="block truncate text-sm font-semibold">{s.display_name}</span>
            <span className="block truncate text-xs text-muted-foreground">{[s.city, s.state].filter(Boolean).join(', ') || s.tagline || 'Zitro Market seller'}</span>
          </span>
        </Link>
      ))}
    </section>
  );
}

/** Pages 2+ of product results, fetched from the indexed search function on demand. */
function MoreResults({ input, total }: { input: SearchInput; total: number }) {
  const q = useInfiniteQuery({
    queryKey: ['public-search-more', input], initialPageParam: 2, enabled: false,
    queryFn: ({ pageParam }) => searchListingsFn({ data: { ...input, page: pageParam } }),
    getNextPageParam: (_l, all) => (24 * (all.length + 1) < total ? all.length + 2 : undefined),
  });
  const rows = q.data?.pages.flatMap(p => p.rows) ?? [];
  const more = !q.data || q.hasNextPage;
  return <>
    {rows.map(l => <ListingCard key={l.slug} l={l} />)}
    {more && <div className="col-span-full py-4 text-center"><Button variant="outline" disabled={q.isFetching} onClick={() => void (q.data ? q.fetchNextPage() : q.refetch())}>{q.isFetching ? 'Loading…' : 'Load more'}</Button></div>}
  </>;
}
