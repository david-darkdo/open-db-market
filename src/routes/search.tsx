import { z } from 'zod';
import { useEffect, useMemo, useRef, useState } from 'react';
import { createFileRoute, Link, useNavigate, stripSearchParams } from '@tanstack/react-router';
import { queryOptions, useInfiniteQuery, useQuery } from '@tanstack/react-query';
import {
  Loader2,
  MapPin,
  Search,
  SlidersHorizontal,
  Store,
  X,
} from 'lucide-react';
import { ListingCard } from '@/components/ListingCard';
import { ServiceCard } from '@/components/ServiceCard';
import { Button } from '@/components/ui/button';
import { Input } from '@/components/ui/input';
import { Label } from '@/components/ui/label';
import {
  Popover,
  PopoverContent,
  PopoverTrigger,
} from '@/components/ui/popover';
import {
  Sheet,
  SheetContent,
  SheetHeader,
  SheetTitle,
  SheetTrigger,
} from '@/components/ui/sheet';
import {
  getServicesMarketplaceFn,
  getTaxonomyFn,
  searchListingsFn,
  searchSellersFn,
} from '@/lib/public.functions';
import { pageHead } from '@/lib/seo';

const NG_STATES = [
  'Abia', 'Adamawa', 'Akwa Ibom', 'Anambra', 'Bauchi', 'Bayelsa', 'Benue', 'Borno',
  'Cross River', 'Delta', 'Ebonyi', 'Edo', 'Ekiti', 'Enugu', 'FCT (Abuja)', 'Gombe',
  'Imo', 'Jigawa', 'Kaduna', 'Kano', 'Katsina', 'Kebbi', 'Kogi', 'Kwara',
  'Lagos', 'Nasarawa', 'Niger', 'Ogun', 'Ondo', 'Osun', 'Oyo', 'Plateau',
  'Rivers', 'Sokoto', 'Taraba', 'Yobe', 'Zamfara'
];

type ListingType = 'all' | 'products' | 'services';

type SearchFilters = {
  q: string;
  type: ListingType;
  category: string;
  sub: string;
  state: string;
  city: string;
};

const SEARCH_PAGE_SIZE = 24;

const searchFirstPageQuery = (f: SearchFilters) =>
  queryOptions({
    queryKey: ['public-search-products-first', f.q, f.category, f.sub, f.state, f.city],
    queryFn: () =>
      searchListingsFn({
        data: {
          q: f.q,
          category: f.category,
          subcategory: f.sub,
          state: f.state,
          city: f.city,
          kind: 'product',
          page: 1,
          limit: SEARCH_PAGE_SIZE,
          seed: `search-prod-${f.q || 'all'}-${f.category || 'all'}-${f.sub || 'all'}`,
        },
      }),
    staleTime: 30_000,
  });

const servicesSearchFirstPageQuery = (f: SearchFilters) =>
  queryOptions({
    queryKey: ['public-search-services-first', f.q, f.category, f.sub, f.state, f.city],
    queryFn: () =>
      getServicesMarketplaceFn({
        data: {
          q: f.q,
          category: f.category,
          subcategory: f.sub,
          state: f.state,
          city: f.city,
          page: 1,
          limit: SEARCH_PAGE_SIZE,
          seed: `search-svc-${f.q || 'all'}-${f.category || 'all'}-${f.sub || 'all'}`,
        },
      }),
    staleTime: 30_000,
  });

const sellersSearchQuery = (q: string) =>
  queryOptions({
    queryKey: ['public-search-sellers', q],
    queryFn: () => (q.trim().length >= 2 ? searchSellersFn({ data: { q: q.trim() } }) : Promise.resolve([])),
    staleTime: 30_000,
  });

const taxonomyQuery = queryOptions({
  queryKey: ['taxonomy'],
  queryFn: () => getTaxonomyFn(),
  staleTime: 5 * 60_000,
});

export const Route = createFileRoute('/search')({
  validateSearch: z.object({
    q: z.string().default('').catch(''),
    type: z.enum(['all', 'products', 'services']).default('all').catch('all'),
    category: z.string().default('').catch(''),
    sub: z.string().default('').catch(''),
    state: z.string().default('').catch(''),
    city: z.string().default('').catch(''),
    niche: z.string().optional().catch(undefined),
    scope: z.string().optional().catch(undefined),
  }),
  search: { middlewares: [stripSearchParams({ q: '', type: 'all' as const, category: '', sub: '', state: '', city: '' })] },
  loaderDeps: ({ search: { niche: _niche, scope: _scope, ...rest } }) => rest as SearchFilters,
  loader: async ({ context, deps }) => {
    const taxonomyPromise = context.queryClient.ensureQueryData(taxonomyQuery);
    const productsPromise =
      deps.type === 'all' || deps.type === 'products'
        ? context.queryClient.ensureQueryData(searchFirstPageQuery(deps))
        : Promise.resolve({ rows: [], total: 0, hasMore: false });
    const servicesPromise =
      deps.type === 'all' || deps.type === 'services'
        ? context.queryClient.ensureQueryData(servicesSearchFirstPageQuery(deps))
        : Promise.resolve({ items: [], total: 0, hasMore: false });
    if (deps.q.trim().length >= 2) {
      void context.queryClient.ensureQueryData(sellersSearchQuery(deps.q));
    }

    const [taxonomy, firstProducts, firstServices] = await Promise.all([
      taxonomyPromise,
      productsPromise,
      servicesPromise,
    ]);
    return { taxonomy, firstProducts, firstServices };
  },
  head: () =>
    pageHead(
      'Search Marketplace — Zitro Market',
      'Search products, verified services, and storefronts on Zitro Market.',
      { noindex: true, follow: true }
    ),
  errorComponent: () => (
    <main className="mx-auto max-w-6xl px-4 py-16 text-center">
      <p role="alert" className="text-base font-semibold">Search could not load.</p>
      <p className="mt-1 text-xs text-muted-foreground">Please refresh or try a different term.</p>
    </main>
  ),
  component: SearchPage,
});

function SearchPage() {
  const search = Route.useSearch();
  const loaderData = Route.useLoaderData();
  const navigate = useNavigate();
  const loadMoreSentinelRef = useRef<HTMLDivElement | null>(null);

  const [draftQuery, setDraftQuery] = useState(search.q);
  // Separate desktop and mobile states to avoid concurrent portal unmounting conflicts
  const [desktopFilterOpen, setDesktopFilterOpen] = useState(false);
  const [mobileFilterOpen, setMobileFilterOpen] = useState(false);

  useEffect(() => {
    setDraftQuery(search.q);
  }, [search.q]);

  const { data: taxData } = useQuery({ ...taxonomyQuery, initialData: loaderData?.taxonomy });
  const tax = taxData ?? { niches: [], categories: [], subcategories: [] };
  const niches = Array.isArray(tax.niches) ? tax.niches : [];
  const categories = Array.isArray(tax.categories) ? tax.categories : [];
  const subcategories = Array.isArray(tax.subcategories) ? tax.subcategories : [];

  const productsInfinite = useInfiniteQuery({
    queryKey: ['public-search-products-infinite', search.q, search.category, search.sub, search.state, search.city],
    enabled: search.type === 'all' || search.type === 'products',
    initialPageParam: 1,
    initialData: () =>
      (search.type === 'all' || search.type === 'products') && loaderData?.firstProducts?.rows
        ? {
            pages: [loaderData.firstProducts],
            pageParams: [1],
          }
        : undefined,
    queryFn: ({ pageParam }) =>
      searchListingsFn({
        data: {
          q: search.q,
          category: search.category,
          subcategory: search.sub,
          state: search.state,
          city: search.city,
          kind: 'product',
          page: Number(pageParam) || 1,
          limit: SEARCH_PAGE_SIZE,
          seed: `search-prod-${search.q || 'all'}-${search.category || 'all'}-${search.sub || 'all'}`,
        },
      }),
    getNextPageParam: (lastPage, allPages) => {
      if ((lastPage as any)?.hasMore) {
        return allPages.length + 1;
      }
      const loadedCount = allPages.reduce((acc, p) => acc + (p?.rows?.length ?? 0), 0);
      if ((lastPage?.rows?.length ?? 0) >= SEARCH_PAGE_SIZE && loadedCount < (lastPage?.total ?? 0)) {
        return allPages.length + 1;
      }
      return undefined;
    },
    staleTime: 30_000,
  });

  const servicesInfinite = useInfiniteQuery({
    queryKey: ['public-search-services-infinite', search.q, search.category, search.sub, search.state, search.city],
    enabled: search.type === 'all' || search.type === 'services',
    initialPageParam: 1,
    initialData: () =>
      (search.type === 'all' || search.type === 'services') && loaderData?.firstServices?.items
        ? {
            pages: [loaderData.firstServices],
            pageParams: [1],
          }
        : undefined,
    queryFn: ({ pageParam }) =>
      getServicesMarketplaceFn({
        data: {
          q: search.q,
          category: search.category,
          subcategory: search.sub,
          state: search.state,
          city: search.city,
          page: Number(pageParam) || 1,
          limit: SEARCH_PAGE_SIZE,
          seed: `search-svc-${search.q || 'all'}-${search.category || 'all'}-${search.sub || 'all'}`,
        },
      }),
    getNextPageParam: (lastPage, allPages) => {
      if ((lastPage as any)?.hasMore) {
        return allPages.length + 1;
      }
      const loadedCount = allPages.reduce((acc, p) => acc + (p?.items?.length ?? 0), 0);
      if ((lastPage?.items?.length ?? 0) >= SEARCH_PAGE_SIZE && loadedCount < (lastPage?.total ?? 0)) {
        return allPages.length + 1;
      }
      return undefined;
    },
    staleTime: 30_000,
  });

  const { data: sellersData = [] } = useQuery({
    ...sellersSearchQuery(search.q),
    enabled: search.q.trim().length >= 2,
  });

  const productRows = useMemo(() => {
    const seen = new Set<string>();
    const list: any[] = [];
    for (const page of productsInfinite.data?.pages ?? []) {
      for (const r of page?.rows ?? []) {
        const key = r.listing_id || r.slug;
        if (!key || seen.has(key)) continue;
        seen.add(key);
        list.push(r);
      }
    }
    return list;
  }, [productsInfinite.data?.pages]);

  const serviceItems = useMemo(() => {
    const seen = new Set<string>();
    const list: any[] = [];
    for (const page of servicesInfinite.data?.pages ?? []) {
      for (const s of page?.items ?? []) {
        const key = s.id || s.slug;
        if (!key || seen.has(key)) continue;
        seen.add(key);
        list.push(s);
      }
    }
    return list;
  }, [servicesInfinite.data?.pages]);

  const sellerRows = sellersData ?? [];

  const hasMoreProducts = (search.type === 'all' || search.type === 'products') && Boolean(productsInfinite.hasNextPage);
  const hasMoreServices = (search.type === 'all' || search.type === 'services') && Boolean(servicesInfinite.hasNextPage);
  const hasNextPage = hasMoreProducts || hasMoreServices;
  const isFetchingNextPage = productsInfinite.isFetchingNextPage || servicesInfinite.isFetchingNextPage;

  // Automatic infinite scroll observer on /search
  useEffect(() => {
    const sentinel = loadMoreSentinelRef.current;
    if (!sentinel || !hasNextPage) return;

    const observer = new IntersectionObserver(
      (entries) => {
        const first = entries[0];
        if (first?.isIntersecting && !isFetchingNextPage) {
          if (hasMoreProducts) void productsInfinite.fetchNextPage();
          if (hasMoreServices) void servicesInfinite.fetchNextPage();
        }
      },
      { rootMargin: '500px 0px' }
    );

    observer.observe(sentinel);
    return () => observer.disconnect();
  }, [
    hasNextPage,
    hasMoreProducts,
    hasMoreServices,
    isFetchingNextPage,
    productsInfinite,
    servicesInfinite,
    productRows.length,
    serviceItems.length,
  ]);

  const handleSearchSubmit = (e: React.FormEvent) => {
    e.preventDefault();
    void navigate({
      to: '/search',
      search: (prev) => ({
        ...prev,
        q: draftQuery.trim(),
      }),
    });
  };

  const handleApplyFilters = (filters: Partial<SearchFilters>) => {
    setDesktopFilterOpen(false);
    setMobileFilterOpen(false);
    void navigate({
      to: '/search',
      search: (prev) => ({
        ...prev,
        ...filters,
      }),
    });
  };

  const handleResetFilters = () => {
    setDesktopFilterOpen(false);
    setMobileFilterOpen(false);
    void navigate({
      to: '/search',
      search: () => ({
        q: search.q,
        type: 'all',
        category: '',
        sub: '',
        state: '',
        city: '',
      }),
    });
  };

  const activeFiltersCount =
    (search.type !== 'all' ? 1 : 0) +
    (search.category ? 1 : 0) +
    (search.sub ? 1 : 0) +
    (search.state ? 1 : 0) +
    (search.city ? 1 : 0);

  const activeCatObj = search.category ? categories.find((c) => c.slug === search.category) : null;
  const activeSubObj = search.sub ? subcategories.find((s) => s.slug === search.sub) : null;

  // Interleave already-diversified products and services into a unified mixed result stream for "all" mode
  type MixedResult =
    | { kind: 'product'; data: (typeof productRows)[0] }
    | { kind: 'service'; data: (typeof serviceItems)[0] };

  const mixedStream: MixedResult[] = [];
  if (search.type === 'all') {
    let pIdx = 0;
    let sIdx = 0;
    while (pIdx < productRows.length || sIdx < serviceItems.length) {
      // Interleave up to 3 diversified products then 1 diversified service per cycle
      for (let i = 0; i < 3 && pIdx < productRows.length; i++) {
        mixedStream.push({ kind: 'product', data: productRows[pIdx++] });
      }
      if (sIdx < serviceItems.length) {
        mixedStream.push({ kind: 'service', data: serviceItems[sIdx++] });
      }
    }
  }

  const hasAnyResults =
    (search.type === 'all' && (productRows.length > 0 || serviceItems.length > 0)) ||
    (search.type === 'products' && productRows.length > 0) ||
    (search.type === 'services' && serviceItems.length > 0) ||
    (search.q.trim().length >= 2 && sellerRows.length > 0);

  return (
    <main className="mx-auto min-h-[75vh] max-w-6xl px-4 pb-16 pt-4">
      {/* Primary Search Bar with Filter Sliders Icon */}
      <form onSubmit={handleSearchSubmit} className="relative flex items-center gap-2">
        <div className="relative flex-1">
          <Search className="absolute left-3.5 top-1/2 -translate-y-1/2 size-4 text-muted-foreground" />
          <input
            value={draftQuery}
            onChange={(e) => setDraftQuery(e.target.value)}
            placeholder="Search products, dimensions (e.g. 60x120), services, or sellers…"
            aria-label="Search Zitro Market"
            className="h-11 w-full rounded-full border bg-card pl-10 pr-9 text-sm outline-none placeholder:text-muted-foreground focus:border-primary focus:ring-1 focus:ring-primary transition"
          />
          {draftQuery && (
            <button
              type="button"
              onClick={() => {
                setDraftQuery('');
                void navigate({ to: '/search', search: (p) => ({ ...p, q: '' }) });
              }}
              className="absolute right-3 top-1/2 -translate-y-1/2 text-muted-foreground hover:text-foreground"
              aria-label="Clear search input"
            >
              <X className="size-4" />
            </button>
          )}
        </div>

        {/* Desktop Filter Popover */}
        <div className="hidden sm:block">
          <Popover open={desktopFilterOpen} onOpenChange={setDesktopFilterOpen}>
            <PopoverTrigger asChild>
              <Button
                type="button"
                variant={activeFiltersCount > 0 ? 'default' : 'outline'}
                className="h-11 rounded-full px-4 font-semibold text-xs gap-1.5"
                aria-label="Filter search results"
              >
                <SlidersHorizontal className="size-4" />
                <span>Filters</span>
                {activeFiltersCount > 0 && (
                  <span className="ml-1 grid size-4.5 place-items-center rounded-full bg-primary-foreground text-[10px] font-bold text-primary">
                    {activeFiltersCount}
                  </span>
                )}
              </Button>
            </PopoverTrigger>
            <PopoverContent align="end" className="w-88 p-5">
              <FilterPanel
                search={search}
                niches={niches}
                categories={categories}
                subcategories={subcategories}
                onApply={handleApplyFilters}
                onReset={handleResetFilters}
              />
            </PopoverContent>
          </Popover>
        </div>

        {/* Mobile Filter Sheet */}
        <div className="sm:hidden">
          <Sheet open={mobileFilterOpen} onOpenChange={setMobileFilterOpen}>
            <SheetTrigger asChild>
              <Button
                type="button"
                variant={activeFiltersCount > 0 ? 'default' : 'outline'}
                className="h-11 rounded-full px-3.5 font-semibold text-xs gap-1"
                aria-label="Filter search results"
              >
                <SlidersHorizontal className="size-4" />
                {activeFiltersCount > 0 && (
                  <span className="grid size-4 place-items-center rounded-full bg-primary-foreground text-[10px] font-bold text-primary">
                    {activeFiltersCount}
                  </span>
                )}
              </Button>
            </SheetTrigger>
            <SheetContent side="bottom" className="max-h-[85vh] rounded-t-3xl overflow-y-auto p-6">
              <SheetHeader className="mb-4 text-left">
                <SheetTitle className="font-display text-lg font-bold">Filter Search</SheetTitle>
              </SheetHeader>
              <FilterPanel
                search={search}
                niches={niches}
                categories={categories}
                subcategories={subcategories}
                onApply={handleApplyFilters}
                onReset={handleResetFilters}
              />
            </SheetContent>
          </Sheet>
        </div>
      </form>

      {/* Active Filter Chips */}
      {(search.type !== 'all' || search.category || search.sub || search.state || search.city) && (
        <div className="mt-3 flex flex-wrap items-center gap-2 text-xs">
          <span className="font-semibold text-muted-foreground">Active Filters:</span>

          {search.type !== 'all' && (
            <button
              type="button"
              onClick={() => handleApplyFilters({ type: 'all' })}
              className="inline-flex items-center gap-1 rounded-full bg-primary/10 px-2.5 py-1 font-bold text-primary hover:bg-primary/20"
            >
              Type: {search.type === 'products' ? 'Products' : 'Services'}
              <X className="size-3" />
            </button>
          )}

          {activeCatObj && (
            <button
              type="button"
              onClick={() => handleApplyFilters({ category: '', sub: '' })}
              className="inline-flex items-center gap-1 rounded-full bg-primary/10 px-2.5 py-1 font-bold text-primary hover:bg-primary/20"
            >
              Category: {activeCatObj.name}
              <X className="size-3" />
            </button>
          )}

          {activeSubObj && (
            <button
              type="button"
              onClick={() => handleApplyFilters({ sub: '' })}
              className="inline-flex items-center gap-1 rounded-full bg-secondary px-2.5 py-1 font-semibold text-foreground hover:bg-secondary/80"
            >
              Subcategory: {activeSubObj.name}
              <X className="size-3" />
            </button>
          )}

          {search.state && (
            <button
              type="button"
              onClick={() => handleApplyFilters({ state: '' })}
              className="inline-flex items-center gap-1 rounded-full bg-secondary px-2.5 py-1 font-semibold text-foreground hover:bg-secondary/80"
            >
              State: {search.state}
              <X className="size-3" />
            </button>
          )}

          {search.city && (
            <button
              type="button"
              onClick={() => handleApplyFilters({ city: '' })}
              className="inline-flex items-center gap-1 rounded-full bg-secondary px-2.5 py-1 font-semibold text-foreground hover:bg-secondary/80"
            >
              City: {search.city}
              <X className="size-3" />
            </button>
          )}

          <Button
            variant="ghost"
            size="sm"
            onClick={handleResetFilters}
            className="h-6 px-2 text-[11px] font-semibold text-muted-foreground hover:text-foreground"
          >
            Clear All
          </Button>
        </div>
      )}

      {/* Main Results Grid — Directly beneath search & filter chips without inventory count disclosure */}
      <div className="mt-5 space-y-8">
        {/* Verified Public Storefronts (only rendered if meaningful search query >= 2 chars) */}
        {search.q.trim().length >= 2 && sellerRows.length > 0 && (
          <section aria-label="Verified Storefronts" className="pb-2">
            <h2 className="mb-3 font-display text-sm font-bold text-foreground flex items-center gap-2">
              <Store className="size-4 text-primary" />
              <span>Verified Storefronts</span>
            </h2>
            <div className="grid gap-3 sm:grid-cols-2 md:grid-cols-3">
              {sellerRows.map((s: any) => (
                <Link
                  key={s.slug}
                  to="/s/$slug"
                  params={{ slug: s.slug }}
                  className="flex items-center gap-3 rounded-xl border bg-card p-3 shadow-xs hover:border-primary/50 transition"
                >
                  <div className="grid size-10 shrink-0 place-items-center rounded-full bg-secondary text-xs font-bold text-primary">
                    {s.display_name.charAt(0).toUpperCase()}
                  </div>
                  <div className="min-w-0 flex-1">
                    <p className="truncate text-xs font-bold text-foreground">{s.display_name}</p>
                    {s.tagline && <p className="truncate text-[11px] text-muted-foreground">{s.tagline}</p>}
                    {(s.city || s.state) && (
                      <p className="flex items-center gap-1 text-[10px] text-muted-foreground">
                        <MapPin className="size-2.5 shrink-0" />
                        {[s.city, s.state].filter(Boolean).join(', ')}
                      </p>
                    )}
                  </div>
                </Link>
              ))}
            </div>
          </section>
        )}

        {/* Unified Mixed Results Stream (Type === 'all') */}
        {search.type === 'all' && mixedStream.length > 0 && (
          <div className="grid grid-cols-2 gap-3 md:grid-cols-4">
            {mixedStream.map((item) =>
              item.kind === 'product' ? (
                <ListingCard key={`p-${item.data.listing_id || item.data.id}`} l={item.data} />
              ) : (
                <ServiceCard
                  key={`s-${item.data.id}`}
                  s={{
                    id: item.data.id,
                    slug: item.data.slug,
                    title: item.data.title,
                    description: item.data.description,
                    amount: item.data.amount,
                    currency_code: item.data.currency_code,
                    price_unit: item.data.price_unit,
                    is_starting_price: item.data.is_starting_price,
                    city: item.data.city,
                    state: item.data.state,
                    primary_media_path: item.data.service_media?.[0]?.media?.storage_path ?? null,
                    primary_media_kind: item.data.service_media?.[0]?.media?.kind ?? 'image',
                    category_name: item.data.category?.name ?? null,
                    seller_id: item.data.seller_id,
                    seller_name: item.data.store?.display_name ?? null,
                    seller_slug: item.data.store?.slug ?? null,
                    seller_avatar_path: item.data.store?.avatar?.storage_path ?? null,
                    seller_verified: item.data.seller?.is_verified ?? null,
                    seller_whatsapp: item.data.seller?.whatsapp_e164 ?? null,
                  }}
                />
              )
            )}
          </div>
        )}

        {/* Products-Only Grid (Type === 'products') */}
        {search.type === 'products' && productRows.length > 0 && (
          <div className="grid grid-cols-2 gap-3 md:grid-cols-4">
            {productRows.map((p: any) => (
              <ListingCard key={`p-${p.listing_id || p.id}`} l={p} />
            ))}
          </div>
        )}

        {/* Services-Only Grid (Type === 'services') */}
        {search.type === 'services' && serviceItems.length > 0 && (
          <div className="grid grid-cols-2 gap-3 md:grid-cols-4">
            {serviceItems.map((s: any) => {
              const primaryMedia = s.service_media?.[0]?.media;
              const store = s.store;
              const seller = s.seller;
              return (
                <ServiceCard
                  key={`s-${s.id}`}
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
        )}

        {/* Global Empty State */}
        {!hasAnyResults && !productsInfinite.isLoading && !servicesInfinite.isLoading && (
          <div className="py-16 text-center space-y-3">
            <Search className="mx-auto size-10 text-muted-foreground/40" />
            <p className="text-base font-semibold text-foreground">No marketplace matches found</p>
            <p className="mx-auto max-w-sm text-xs text-muted-foreground">
              Try adjusting your keywords, broadening your location, or clearing discipline filters.
            </p>
            <Button variant="outline" size="sm" onClick={handleResetFilters} className="mt-2">
              Reset All Filters
            </Button>
          </div>
        )}

        {/* Automatic scroll sentinel */}
        <div ref={loadMoreSentinelRef} className="h-6 w-full" aria-hidden="true" />
        {isFetchingNextPage && (
          <div className="flex items-center justify-center gap-2 py-6 text-xs font-medium text-muted-foreground">
            <Loader2 className="size-4 animate-spin text-primary" />
            <span>Loading more marketplace results…</span>
          </div>
        )}
      </div>
    </main>
  );
}

/** Advanced Filters Panel used in Popover (desktop) and Sheet (mobile) */
function FilterPanel({
  search,
  niches,
  categories,
  subcategories,
  onApply,
  onReset,
}: {
  search: SearchFilters;
  niches: any[];
  categories: any[];
  subcategories: any[];
  onApply: (filters: Partial<SearchFilters>) => void;
  onReset: () => void;
}) {
  const [draftType, setDraftType] = useState<ListingType>(search.type);
  const [draftCat, setDraftCat] = useState(search.category);
  const [draftSub, setDraftSub] = useState(search.sub);
  const [draftState, setDraftState] = useState(search.state);
  const [draftCity, setDraftCity] = useState(search.city);

  const productNicheIds = new Set(niches.filter((n) => n.mode === 'product').map((n) => n.id));
  const serviceNicheIds = new Set(niches.filter((n) => n.mode === 'service').map((n) => n.id));

  // Filter eligible categories based on draftType
  const eligibleCategories = categories.filter((c) => {
    if (draftType === 'products') return productNicheIds.has(c.niche_id);
    if (draftType === 'services') return serviceNicheIds.has(c.niche_id);
    return true;
  });

  const activeCategoryObj = draftCat ? categories.find((c) => c.slug === draftCat) : null;
  const eligibleSubcategories = activeCategoryObj
    ? subcategories.filter((s) => s.category_id === activeCategoryObj.id)
    : [];

  const handleTypeChange = (newType: ListingType) => {
    setDraftType(newType);
    if (draftCat) {
      const cat = categories.find((c) => c.slug === draftCat);
      if (cat) {
        const isProduct = productNicheIds.has(cat.niche_id);
        const isService = serviceNicheIds.has(cat.niche_id);
        if (newType === 'products' && !isProduct) {
          setDraftCat('');
          setDraftSub('');
        } else if (newType === 'services' && !isService) {
          setDraftCat('');
          setDraftSub('');
        }
      }
    }
  };

  const handleCategoryChange = (newCat: string) => {
    setDraftCat(newCat);
    setDraftSub('');
  };

  return (
    <div className="space-y-4 text-xs">
      {/* Listing Type Selection */}
      <div className="space-y-1.5">
        <Label className="text-xs font-bold uppercase tracking-wider text-muted-foreground">Listing Type</Label>
        <div className="grid grid-cols-3 gap-1.5">
          {(['all', 'products', 'services'] as const).map((t) => (
            <button
              key={t}
              type="button"
              onClick={() => handleTypeChange(t)}
              className={`rounded-lg py-1.5 font-semibold text-xs capitalize transition ${
                draftType === t
                  ? 'bg-primary text-primary-foreground shadow-xs'
                  : 'border bg-card text-muted-foreground hover:bg-secondary'
              }`}
            >
              {t}
            </button>
          ))}
        </div>
      </div>

      {/* Category Dropdown */}
      <div className="space-y-1.5">
        <Label className="text-xs font-bold uppercase tracking-wider text-muted-foreground">Category</Label>
        <select
          value={draftCat}
          onChange={(e) => handleCategoryChange(e.target.value)}
          className="w-full rounded-lg border bg-background px-3 py-2 text-xs outline-none focus:border-primary"
        >
          <option value="">All Categories</option>
          {eligibleCategories.map((c) => (
            <option key={c.id} value={c.slug}>
              {c.name}
            </option>
          ))}
        </select>
      </div>

      {/* Subcategory Dropdown (if category selected) */}
      {eligibleSubcategories.length > 0 && (
        <div className="space-y-1.5">
          <Label className="text-xs font-bold uppercase tracking-wider text-muted-foreground">Subcategory</Label>
          <select
            value={draftSub}
            onChange={(e) => setDraftSub(e.target.value)}
            className="w-full rounded-lg border bg-background px-3 py-2 text-xs outline-none focus:border-primary"
          >
            <option value="">All Subcategories</option>
            {eligibleSubcategories.map((s) => (
              <option key={s.id} value={s.slug}>
                {s.name}
              </option>
            ))}
          </select>
        </div>
      )}

      {/* Location Filters */}
      <div className="space-y-2 border-t pt-3">
        <Label className="text-xs font-bold uppercase tracking-wider text-muted-foreground">Location</Label>
        <div className="grid grid-cols-2 gap-2">
          <div>
            <select
              value={draftState}
              onChange={(e) => setDraftState(e.target.value)}
              className="w-full rounded-lg border bg-background px-2.5 py-1.5 text-xs outline-none focus:border-primary"
            >
              <option value="">All States</option>
              {NG_STATES.map((st) => (
                <option key={st} value={st}>
                  {st}
                </option>
              ))}
            </select>
          </div>
          <div>
            <Input
              value={draftCity}
              onChange={(e) => setDraftCity(e.target.value)}
              placeholder="City (e.g. Ikeja)"
              className="h-8 text-xs"
            />
          </div>
        </div>
      </div>

      {/* Action Buttons: Clear & Apply */}
      <div className="flex items-center justify-between gap-2 border-t pt-3">
        <Button
          type="button"
          variant="ghost"
          size="sm"
          onClick={() => {
            setDraftType('all');
            setDraftCat('');
            setDraftSub('');
            setDraftState('');
            setDraftCity('');
            onReset();
          }}
          className="text-xs"
        >
          Clear
        </Button>
        <Button
          type="button"
          size="sm"
          onClick={() =>
            onApply({
              type: draftType,
              category: draftCat,
              sub: draftSub,
              state: draftState,
              city: draftCity,
            })
          }
          className="px-5 font-bold text-xs"
        >
          Apply Filters
        </Button>
      </div>
    </div>
  );
}
