import { createFileRoute, Link, useNavigate } from '@tanstack/react-router';
import { queryOptions, useSuspenseQuery } from '@tanstack/react-query';
import { ListingCard } from '@/components/ListingCard';
import { CategoryCarousel } from '@/components/CategoryCarousel';
import { searchListingsFn, getTaxonomyFn, searchSellersFn } from '@/lib/public.functions';
import { pageHead } from '@/lib/seo';
import { Search } from 'lucide-react';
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
    deps.scope === 'sellers' || deps.scope === 'all' ? context.queryClient.ensureQueryData(sellersQuery(deps.q)) : Promise.resolve(),
  ]),
  head: () => pageHead('Search', 'Search products, services and sellers on Open Markets.'),
  errorComponent: () => <p role="alert" className="p-10">Search could not load.</p>,
  notFoundComponent: () => <p>Search unavailable.</p>,
  component: SearchPage,
});

function SearchPage() {
  const { q, category, scope, niche, city } = Route.useSearch();
  const navigate = useNavigate({ from: '/search' });
  const [draft, setDraft] = useState(q);
  const { data } = useSuspenseQuery(searchQuery(q, category, scope, niche, city));
  const { data: tax } = useSuspenseQuery(taxonomyQuery);
  const showSellers = scope === 'sellers' || (scope === 'all' && q);
  const productCats = tax.categories.filter(c => tax.niches.some(n => n.id === c.niche_id && n.mode === 'product')).map(c => ({ name: c.name, slug: c.slug }));
  const set = (patch: Partial<{ q: string; category: string; scope: Scope; niche: string; city: string }>) => navigate({ search: (prev) => ({ ...prev, ...patch }) });
  const activeNiche = tax.niches.find(n => n.slug === niche);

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
          <button
            key={s.id}
            role="tab"
            aria-selected={scope === s.id}
            onClick={() => set({ scope: s.id })}
            className={`shrink-0 rounded-full px-4 py-1.5 text-xs font-semibold ${scope === s.id ? 'bg-primary text-primary-foreground' : 'bg-card text-muted-foreground'}`}
          >
            {s.label}
          </button>
        ))}
      </div>
      <CategoryCarousel
        items={productCats}
        direction="right"
        selected={category}
        makeLink={(slug) => ({ to: '/search', search: { q, category: slug === category ? '' : slug, scope } })}
        label="Product categories"
      />
      {(activeNiche || city) && (
        <div className="flex flex-wrap items-center gap-2 pt-1 text-xs">
          {activeNiche && <button type="button" onClick={() => set({ niche: '' })} className="rounded-full bg-accent px-3 py-1 font-semibold text-accent-foreground">Niche: {activeNiche.name} ✕</button>}
          {city && <button type="button" onClick={() => set({ city: '' })} className="rounded-full bg-accent px-3 py-1 font-semibold text-accent-foreground">Location: {city} ✕</button>}
        </div>
      )}
      <p className="my-3 text-xs text-muted-foreground" aria-live="polite">{data.total} result{data.total === 1 ? '' : 's'}</p>
      {scope !== 'sellers' && (
        <div className="grid grid-cols-2 gap-3 md:grid-cols-4">
          {data.rows.map(l => <ListingCard key={l.slug} l={l} />)}
        </div>
      )}
      {scope !== 'sellers' && !data.rows.length && <p className="py-12 text-center text-sm text-muted-foreground">No published results match this search.</p>}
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
            <span className="block truncate text-xs text-muted-foreground">{[s.city, s.state].filter(Boolean).join(', ') || s.tagline || 'Open Markets seller'}</span>
          </span>
        </Link>
      ))}
    </section>
  );
}
