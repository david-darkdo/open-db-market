import { z } from 'zod';
import { useEffect, useMemo, useRef, useState, useCallback } from 'react';
import { createFileRoute, Link, useNavigate, stripSearchParams } from '@tanstack/react-router';
import { queryOptions, useInfiniteQuery, useQuery } from '@tanstack/react-query';
import {
  Briefcase,
  Layers,
  Loader2,
  MapPin,
  Search,
  ShoppingBag,
  SlidersHorizontal,
  Store,
  Wrench,
  X,
} from 'lucide-react';
import { ListingCard } from '@/components/ListingCard';
import { ServiceCard } from '@/components/ServiceCard';
import { ProviderCard } from '@/components/ProviderCard';
import { ShowroomCard } from '@/components/ShowroomCard';
import { MarketplaceMap, type MapBounds } from '@/components/map/MarketplaceMap';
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
import { getTaxonomyFn } from '@/lib/public.functions';
import {
  searchProductsV2Fn,
  searchServicesV2Fn,
  searchProvidersV2Fn,
  searchShowroomsV2Fn,
  searchLocationFeedV2Fn,
  logSearchEventFn,
  type ProductV2Item,
  type ServiceV2Item,
  type ProviderV2Item,
  type ShowroomV2Item,
  type LocationFeedV2Item,
} from '@/lib/search.functions';
import { pageHead } from '@/lib/seo';

const NG_STATES = [
  'Abia', 'Adamawa', 'Akwa Ibom', 'Anambra', 'Bauchi', 'Bayelsa', 'Benue', 'Borno',
  'Cross River', 'Delta', 'Ebonyi', 'Edo', 'Ekiti', 'Enugu', 'FCT (Abuja)', 'Gombe',
  'Imo', 'Jigawa', 'Kaduna', 'Kano', 'Katsina', 'Kebbi', 'Kogi', 'Kwara',
  'Lagos', 'Nasarawa', 'Niger', 'Ogun', 'Ondo', 'Osun', 'Oyo', 'Plateau',
  'Rivers', 'Sokoto', 'Taraba', 'Yobe', 'Zamfara'
];

export type DiscoveryTab = 'products' | 'services' | 'providers' | 'showrooms' | 'location';

const DISCOVERY_TABS = [
  { id: 'products' as const, label: 'Products', icon: ShoppingBag },
  { id: 'services' as const, label: 'Services', icon: Wrench },
  { id: 'providers' as const, label: 'Service Providers', icon: Briefcase },
  { id: 'showrooms' as const, label: 'Product Showrooms', icon: Store },
  { id: 'location' as const, label: 'Location', icon: MapPin },
] as const;

type SearchFilters = {
  q: string;
  tab: DiscoveryTab;
  category: string;
  sub: string;
  state: string;
  city: string;
  min_price?: number;
  max_price?: number;
};

const SEARCH_PAGE_SIZE = 24;

const taxonomyQuery = queryOptions({
  queryKey: ['taxonomy'],
  queryFn: () => getTaxonomyFn(),
  staleTime: 5 * 60_000,
});

export const Route = createFileRoute('/search')({
  validateSearch: z.object({
    q: z.string().default('').catch(''),
    tab: z.enum(['products', 'services', 'providers', 'showrooms', 'location']).default('products').catch('products'),
    type: z.enum(['all', 'products', 'services']).optional().catch(undefined),
    category: z.string().default('').catch(''),
    sub: z.string().default('').catch(''),
    state: z.string().default('').catch(''),
    city: z.string().default('').catch(''),
    min_price: z.coerce.number().optional().catch(undefined),
    max_price: z.coerce.number().optional().catch(undefined),
    niche: z.string().optional().catch(undefined),
    scope: z.string().optional().catch(undefined),
  }),
  search: {
    middlewares: [
      stripSearchParams({
        q: '',
        tab: 'products' as const,
        category: '',
        sub: '',
        state: '',
        city: '',
      }),
    ],
  },
  loaderDeps: ({ search: { niche: _niche, scope: _scope, type: legacyType, tab, ...rest } }) => {
    const effectiveTab: DiscoveryTab = tab || (legacyType === 'services' ? 'services' : 'products');
    return { ...rest, tab: effectiveTab } as SearchFilters;
  },
  loader: async ({ context, deps }) => {
    const taxonomyPromise = context.queryClient.ensureQueryData(taxonomyQuery);
    const [taxonomy] = await Promise.all([taxonomyPromise]);
    return { taxonomy };
  },
  head: () =>
    pageHead(
      'Search Marketplace — Zitro Market',
      'Discover products, verified services, artisans, and product showrooms on Zitro Market.',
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

  // Map legacy type parameter if present
  const currentTab: DiscoveryTab = search.tab || (search.type === 'services' ? 'services' : 'products');

  const [draftQuery, setDraftQuery] = useState(search.q);
  const [desktopFilterOpen, setDesktopFilterOpen] = useState(false);
  const [mobileFilterOpen, setMobileFilterOpen] = useState(false);

  // Viewport bounds for map-led location discovery
  const [mapBounds, setMapBounds] = useState<MapBounds | null>(null);
  const [selectedMapId, setSelectedMapId] = useState<string | null>(null);

  useEffect(() => {
    setDraftQuery(search.q);
  }, [search.q]);

  const { data: taxData } = useQuery({ ...taxonomyQuery, initialData: loaderData?.taxonomy });
  const tax = taxData ?? { niches: [], categories: [], subcategories: [] };
  const niches = Array.isArray(tax.niches) ? tax.niches : [];
  const categories = Array.isArray(tax.categories) ? tax.categories : [];
  const subcategories = Array.isArray(tax.subcategories) ? tax.subcategories : [];

  // ============================================================================
  // 1. PRODUCTS QUERY
  // ============================================================================
  const productsQuery = useInfiniteQuery({
    queryKey: ['v2-products', search.q, search.category, search.sub, search.state, search.city, search.min_price, search.max_price],
    enabled: currentTab === 'products',
    initialPageParam: 1,
    queryFn: ({ pageParam }) =>
      searchProductsV2Fn({
        data: {
          q: search.q,
          category: search.category,
          subcategory: search.sub,
          state: search.state,
          city: search.city,
          minPrice: search.min_price,
          maxPrice: search.max_price,
          page: Number(pageParam) || 1,
          limit: SEARCH_PAGE_SIZE,
        },
      }),
    getNextPageParam: (lastPage, allPages) => (lastPage?.hasMore ? allPages.length + 1 : undefined),
    staleTime: 30_000,
  });

  // ============================================================================
  // 2. SERVICES QUERY
  // ============================================================================
  const servicesQuery = useInfiniteQuery({
    queryKey: ['v2-services', search.q, search.category, search.sub, search.state, search.city],
    enabled: currentTab === 'services',
    initialPageParam: 1,
    queryFn: ({ pageParam }) =>
      searchServicesV2Fn({
        data: {
          q: search.q,
          category: search.category,
          subcategory: search.sub,
          state: search.state,
          city: search.city,
          page: Number(pageParam) || 1,
          limit: SEARCH_PAGE_SIZE,
        },
      }),
    getNextPageParam: (lastPage, allPages) => (lastPage?.hasMore ? allPages.length + 1 : undefined),
    staleTime: 30_000,
  });

  // ============================================================================
  // 3. SERVICE PROVIDERS QUERY
  // ============================================================================
  const providersQuery = useInfiniteQuery({
    queryKey: ['v2-providers', search.q, search.state, search.city],
    enabled: currentTab === 'providers',
    initialPageParam: 1,
    queryFn: ({ pageParam }) =>
      searchProvidersV2Fn({
        data: {
          q: search.q,
          state: search.state,
          city: search.city,
          page: Number(pageParam) || 1,
          limit: SEARCH_PAGE_SIZE,
        },
      }),
    getNextPageParam: (lastPage, allPages) => (lastPage?.hasMore ? allPages.length + 1 : undefined),
    staleTime: 30_000,
  });

  // ============================================================================
  // 4. PRODUCT SHOWROOMS QUERY
  // ============================================================================
  const showroomsQuery = useInfiniteQuery({
    queryKey: ['v2-showrooms', search.q, search.state, search.city],
    enabled: currentTab === 'showrooms',
    initialPageParam: 1,
    queryFn: ({ pageParam }) =>
      searchShowroomsV2Fn({
        data: {
          q: search.q,
          state: search.state,
          city: search.city,
          page: Number(pageParam) || 1,
          limit: SEARCH_PAGE_SIZE,
        },
      }),
    getNextPageParam: (lastPage, allPages) => (lastPage?.hasMore ? allPages.length + 1 : undefined),
    staleTime: 30_000,
  });

  // ============================================================================
  // 5. LOCATION FEED QUERY (Viewport responsive)
  // ============================================================================
  const locationFeedQuery = useInfiniteQuery({
    queryKey: [
      'v2-location-feed',
      search.q,
      search.category,
      mapBounds?.minLat,
      mapBounds?.maxLat,
      mapBounds?.minLng,
      mapBounds?.maxLng,
    ],
    enabled: currentTab === 'location',
    initialPageParam: 1,
    queryFn: ({ pageParam }) =>
      searchLocationFeedV2Fn({
        data: {
          q: search.q,
          category: search.category,
          minLat: mapBounds?.minLat,
          maxLat: mapBounds?.maxLat,
          minLng: mapBounds?.minLng,
          maxLng: mapBounds?.maxLng,
          page: Number(pageParam) || 1,
          limit: SEARCH_PAGE_SIZE,
        },
      }),
    getNextPageParam: (lastPage, allPages) => (lastPage?.hasMore ? allPages.length + 1 : undefined),
    staleTime: 30_000,
  });

  // Flattened lists
  const productItems = useMemo<ProductV2Item[]>(() => {
    return productsQuery.data?.pages.flatMap((p) => p?.items ?? []) ?? [];
  }, [productsQuery.data?.pages]);

  const serviceItems = useMemo<ServiceV2Item[]>(() => {
    return servicesQuery.data?.pages.flatMap((p) => p?.items ?? []) ?? [];
  }, [servicesQuery.data?.pages]);

  const providerItems = useMemo<ProviderV2Item[]>(() => {
    return providersQuery.data?.pages.flatMap((p) => p?.items ?? []) ?? [];
  }, [providersQuery.data?.pages]);

  const showroomItems = useMemo<ShowroomV2Item[]>(() => {
    return showroomsQuery.data?.pages.flatMap((p) => p?.items ?? []) ?? [];
  }, [showroomsQuery.data?.pages]);

  const locationItems = useMemo<LocationFeedV2Item[]>(() => {
    return locationFeedQuery.data?.pages.flatMap((p) => p?.items ?? []) ?? [];
  }, [locationFeedQuery.data?.pages]);

  // Interleaves products and services in a unified stream for 'All' mode / location feed
  type MixedResult =
    | { kind: 'product'; data: LocationFeedV2Item }
    | { kind: 'service'; data: LocationFeedV2Item };

  const mixedStream: MixedResult[] = useMemo(() => {
    return locationItems.map((item) => ({
      kind: item.entity_type === 'product' ? ('product' as const) : ('service' as const),
      data: item,
    }));
  }, [locationItems]);

  // Telemetry Logging: Records search event anonymously when search settles
  useEffect(() => {
    if (!search.q || search.q.trim().length === 0) return;
    const start = performance.now();

    const count =
      currentTab === 'products'
        ? productItems.length
        : currentTab === 'services'
        ? serviceItems.length
        : currentTab === 'providers'
        ? providerItems.length
        : currentTab === 'showrooms'
        ? showroomItems.length
        : locationItems.length;

    const timer = setTimeout(() => {
      void logSearchEventFn({
        data: {
          queryRaw: search.q,
          queryNormalized: search.q.toLowerCase().trim(),
          detectedIntent: currentTab,
          sectionTab: currentTab,
          resultsCount: count,
          userCity: search.city || undefined,
          durationMs: Math.round(performance.now() - start),
        },
      });
    }, 600);

    return () => clearTimeout(timer);
  }, [search.q, currentTab, productItems.length, serviceItems.length, providerItems.length, showroomItems.length, locationItems.length, search.city]);

  // Active query pagination helpers
  const activeQuery =
    currentTab === 'products'
      ? productsQuery
      : currentTab === 'services'
      ? servicesQuery
      : currentTab === 'providers'
      ? providersQuery
      : currentTab === 'showrooms'
      ? showroomsQuery
      : locationFeedQuery;

  const hasNextPage = Boolean(activeQuery.hasNextPage);
  const isFetchingNextPage = activeQuery.isFetchingNextPage;
  const isLoading = activeQuery.isLoading;

  // Infinite scroll observer
  useEffect(() => {
    const sentinel = loadMoreSentinelRef.current;
    if (!sentinel || !hasNextPage) return;

    const observer = new IntersectionObserver(
      (entries) => {
        const first = entries[0];
        if (first?.isIntersecting && !isFetchingNextPage) {
          void activeQuery.fetchNextPage();
        }
      },
      { rootMargin: '500px 0px' }
    );

    observer.observe(sentinel);
    return () => observer.disconnect();
  }, [hasNextPage, isFetchingNextPage, activeQuery]);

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

  const handleSelectTab = (tabId: DiscoveryTab) => {
    void navigate({
      to: '/search',
      search: (prev) => ({
        ...prev,
        tab: tabId,
        type: undefined, // remove legacy type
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
        tab: currentTab,
        category: '',
        sub: '',
        state: '',
        city: '',
      }),
    });
  };

  const activeFiltersCount =
    (search.category ? 1 : 0) +
    (search.sub ? 1 : 0) +
    (search.state ? 1 : 0) +
    (search.city ? 1 : 0) +
    (search.min_price || search.max_price ? 1 : 0);

  const activeCatObj = search.category ? categories.find((c) => c.slug === search.category) : null;
  const activeSubObj = search.sub ? subcategories.find((s) => s.slug === search.sub) : null;

  return (
    <main className="mx-auto min-h-[75vh] max-w-6xl px-4 pb-16 pt-4">
      {/* Search Input Bar */}
      <form onSubmit={handleSearchSubmit} className="relative flex items-center gap-2">
        <div className="relative flex-1">
          <Search className="absolute left-3.5 top-1/2 -translate-y-1/2 size-4 text-muted-foreground" />
          <input
            value={draftQuery}
            onChange={(e) => setDraftQuery(e.target.value)}
            placeholder="Search products, dimensions (e.g. 60x120), services, artisans, or showrooms…"
            aria-label="Search Zitro Market"
            className="h-11 w-full rounded-full border bg-card pl-10 pr-9 text-sm outline-none placeholder:text-muted-foreground focus:border-primary focus:ring-1 focus:ring-primary transition shadow-xs"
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
                className="h-11 rounded-full px-4 font-semibold text-xs gap-1.5 shadow-xs"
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
                currentTab={currentTab}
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
                className="h-11 rounded-full px-3.5 font-semibold text-xs gap-1 shadow-xs"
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
                currentTab={currentTab}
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

      {/* 5 Distinct Discovery Horizontal Tabs */}
      <div className="mt-4 flex items-center gap-1.5 overflow-x-auto pb-1 scrollbar-none">
        {DISCOVERY_TABS.map((tab) => {
          const Icon = tab.icon;
          const isActive = currentTab === tab.id;
          return (
            <button
              key={tab.id}
              type="button"
              onClick={() => handleSelectTab(tab.id)}
              className={`flex items-center gap-2 rounded-full px-4 py-2 text-xs font-semibold whitespace-nowrap transition-all ${
                isActive
                  ? 'bg-primary text-primary-foreground shadow-xs'
                  : 'bg-muted/60 text-muted-foreground hover:bg-muted hover:text-foreground'
              }`}
            >
              <Icon className="size-3.5 shrink-0" />
              <span>{tab.label}</span>
            </button>
          );
        })}
      </div>

      {/* Active Filter Chips */}
      {(search.category || search.sub || search.state || search.city) && (
        <div className="mt-3 flex flex-wrap items-center gap-2 text-xs">
          <span className="font-semibold text-muted-foreground">Active Filters:</span>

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

      {/* Discovery Content Area */}
      <div className="mt-5 space-y-6">
        {/* ==================================================================== */}
        {/* TAB 1: PRODUCTS */}
        {/* ==================================================================== */}
        {currentTab === 'products' && (
          <div>
            {isLoading && productItems.length === 0 ? (
              <div className="grid grid-cols-2 gap-3 md:grid-cols-4">
                {Array.from({ length: 8 }).map((_, i) => (
                  <div key={i} className="aspect-square animate-pulse rounded-2xl bg-muted" />
                ))}
              </div>
            ) : productItems.length > 0 ? (
              <div className="grid grid-cols-2 gap-3 md:grid-cols-4">
                {productItems.map((p) => (
                  <div key={p.id} className="relative flex flex-col">
                    <ListingCard
                      l={{
                        id: p.id,
                        slug: p.slug,
                        title: p.title,
                        amount: p.amount,
                        currency_code: p.currency_code,
                        price_unit: p.price_unit,
                        is_starting_price: p.is_starting_price,
                        city: p.city,
                        state: p.state,
                        primary_path: p.primary_path,
                        seller_name: p.seller_name,
                        seller_slug: p.seller_slug,
                        seller_verified: p.seller_verified,
                      }}
                    />
                    {p.distance_km != null && (
                      <span className="mt-1 flex items-center gap-1 text-[10px] text-muted-foreground px-2">
                        <MapPin className="size-2.5 text-primary" />
                        <span>{p.distance_km} km away</span>
                        {p.location_precision === 'approximate_city' && (
                          <span className="text-amber-600 font-medium">(approx. city)</span>
                        )}
                      </span>
                    )}
                  </div>
                ))}
              </div>
            ) : (
              <div className="py-16 text-center space-y-3">
                <ShoppingBag className="mx-auto size-10 text-muted-foreground/40" />
                <p className="text-base font-semibold text-foreground">
                  {search.q ? `No products found for "${search.q}"` : 'No products found'}
                </p>
                <p className="mx-auto max-w-sm text-xs text-muted-foreground">
                  Try adjusting your search terms, clearing filters, or exploring Service Providers.
                </p>
                {activeFiltersCount > 0 && (
                  <Button variant="outline" size="sm" onClick={handleResetFilters} className="mt-2">
                    Reset Filters
                  </Button>
                )}
              </div>
            )}
          </div>
        )}

        {/* ==================================================================== */}
        {/* TAB 2: SERVICES */}
        {/* ==================================================================== */}
        {currentTab === 'services' && (
          <div>
            {isLoading && serviceItems.length === 0 ? (
              <div className="grid grid-cols-2 gap-3 md:grid-cols-4">
                {Array.from({ length: 8 }).map((_, i) => (
                  <div key={i} className="aspect-square animate-pulse rounded-2xl bg-muted" />
                ))}
              </div>
            ) : serviceItems.length > 0 ? (
              <div className="grid grid-cols-2 gap-3 md:grid-cols-4">
                {serviceItems.map((s) => (
                  <div key={s.id} className="relative flex flex-col">
                    <ServiceCard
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
                        primary_media_path: s.media_path,
                        primary_media_kind: 'image',
                        category_name: s.category_name,
                        seller_name: s.seller_name,
                        seller_slug: s.seller_slug,
                        seller_verified: s.seller_verified,
                      }}
                    />
                    {s.distance_km != null && (
                      <span className="mt-1 flex items-center gap-1 text-[10px] text-muted-foreground px-2">
                        <MapPin className="size-2.5 text-primary" />
                        <span>{s.distance_km} km away</span>
                        {s.location_precision === 'approximate_city' && (
                          <span className="text-amber-600 font-medium">(approx. city)</span>
                        )}
                      </span>
                    )}
                  </div>
                ))}
              </div>
            ) : (
              <div className="py-16 text-center space-y-3">
                <Wrench className="mx-auto size-10 text-muted-foreground/40" />
                <p className="text-base font-semibold text-foreground">
                  {search.q ? `No services found for "${search.q}"` : 'No services found'}
                </p>
                <p className="mx-auto max-w-sm text-xs text-muted-foreground">
                  Need a specialist or custom project? Try checking the Service Providers tab.
                </p>
                {activeFiltersCount > 0 && (
                  <Button variant="outline" size="sm" onClick={handleResetFilters} className="mt-2">
                    Reset Filters
                  </Button>
                )}
              </div>
            )}
          </div>
        )}

        {/* ==================================================================== */}
        {/* TAB 3: SERVICE PROVIDERS */}
        {/* ==================================================================== */}
        {currentTab === 'providers' && (
          <div>
            {isLoading && providerItems.length === 0 ? (
              <div className="grid gap-3 sm:grid-cols-2 md:grid-cols-3">
                {Array.from({ length: 6 }).map((_, i) => (
                  <div key={i} className="h-44 animate-pulse rounded-2xl bg-muted" />
                ))}
              </div>
            ) : providerItems.length > 0 ? (
              <div className="grid gap-3 sm:grid-cols-2 md:grid-cols-3">
                {providerItems.map((p) => (
                  <ProviderCard key={p.seller_id} provider={p} />
                ))}
              </div>
            ) : (
              <div className="py-16 text-center space-y-3">
                <Briefcase className="mx-auto size-10 text-muted-foreground/40" />
                <p className="text-base font-semibold text-foreground">
                  {search.q ? `No service providers found for "${search.q}"` : 'No service providers found'}
                </p>
                <p className="mx-auto max-w-sm text-xs text-muted-foreground">
                  Try broadening your location filter or searching with general artisan keywords.
                </p>
                {activeFiltersCount > 0 && (
                  <Button variant="outline" size="sm" onClick={handleResetFilters} className="mt-2">
                    Reset Filters
                  </Button>
                )}
              </div>
            )}
          </div>
        )}

        {/* ==================================================================== */}
        {/* TAB 4: PRODUCT SHOWROOMS */}
        {/* ==================================================================== */}
        {currentTab === 'showrooms' && (
          <div>
            {isLoading && showroomItems.length === 0 ? (
              <div className="grid gap-4 sm:grid-cols-2 md:grid-cols-3">
                {Array.from({ length: 6 }).map((_, i) => (
                  <div key={i} className="h-52 animate-pulse rounded-2xl bg-muted" />
                ))}
              </div>
            ) : showroomItems.length > 0 ? (
              <div className="grid gap-4 sm:grid-cols-2 md:grid-cols-3">
                {showroomItems.map((sh) => (
                  <ShowroomCard key={sh.storefront_id} showroom={sh} />
                ))}
              </div>
            ) : (
              <div className="py-16 text-center space-y-3">
                <Store className="mx-auto size-10 text-muted-foreground/40" />
                <p className="text-base font-semibold text-foreground">
                  {search.q ? `No product showrooms found for "${search.q}"` : 'No product showrooms found'}
                </p>
                <p className="mx-auto max-w-sm text-xs text-muted-foreground">
                  Explore available products or clear your state/city filter.
                </p>
                {activeFiltersCount > 0 && (
                  <Button variant="outline" size="sm" onClick={handleResetFilters} className="mt-2">
                    Reset Filters
                  </Button>
                )}
              </div>
            )}
          </div>
        )}

        {/* ==================================================================== */}
        {/* TAB 5: LOCATION (Interactive Map Hero + Nearby Mixed Feed) */}
        {/* ==================================================================== */}
        {currentTab === 'location' && (
          <div className="space-y-6">
            {/* Interactive Map Hero */}
            <div className="space-y-2">
              <div className="flex items-center justify-between">
                <h2 className="text-sm font-bold flex items-center gap-1.5 text-foreground">
                  <MapPin className="size-4 text-primary" />
                  <span>Geographic Discovery Area</span>
                </h2>
                <span className="text-xs text-muted-foreground">
                  {locationItems.length} result{locationItems.length === 1 ? '' : 's'} in visible map
                </span>
              </div>

              <MarketplaceMap
                items={locationItems}
                selectedId={selectedMapId}
                onSelectItem={(item) => setSelectedMapId(item.id)}
                onViewportChange={setMapBounds}
                className="h-[380px] sm:h-[460px] w-full shadow-sm"
              />
            </div>

            {/* Viewport-responsive Feed Header */}
            <div className="border-t pt-4">
              <h3 className="text-sm font-bold text-foreground mb-3 flex items-center gap-2">
                <Layers className="size-4 text-primary" />
                <span>Nearby Commercial Opportunities</span>
              </h3>

              {isLoading && locationItems.length === 0 ? (
                <div className="grid grid-cols-2 gap-3 md:grid-cols-4">
                  {Array.from({ length: 8 }).map((_, i) => (
                    <div key={i} className="aspect-square animate-pulse rounded-2xl bg-muted" />
                  ))}
                </div>
              ) : locationItems.length > 0 ? (
                <div className="grid grid-cols-2 gap-3 md:grid-cols-4">
                  {mixedStream.map((item) =>
                    item.kind === 'product' ? (
                      <div key={`loc-p-${item.data.id}`} className="relative flex flex-col">
                        <ListingCard
                          l={{
                            id: item.data.id,
                            slug: item.data.slug,
                            title: item.data.title,
                            amount: item.data.amount,
                            currency_code: item.data.currency_code,
                            price_unit: item.data.price_unit,
                            is_starting_price: item.data.is_starting_price,
                            city: item.data.city,
                            state: item.data.state,
                            primary_path: item.data.primary_media_path,
                            seller_name: item.data.seller_name,
                            seller_slug: item.data.seller_slug,
                            seller_verified: item.data.seller_verified,
                          }}
                        />
                        <div className="mt-1 flex items-center gap-1 text-[10px] text-muted-foreground px-2">
                          <MapPin className="size-2.5 text-primary" />
                          <span>{item.data.city || 'Nigeria'}</span>
                          {item.data.location_precision === 'approximate_city' ? (
                            <span className="text-amber-600 font-medium">(approx. city)</span>
                          ) : (
                            <span className="text-emerald-600 font-medium">(exact)</span>
                          )}
                        </div>
                      </div>
                    ) : (
                      <div key={`loc-s-${item.data.id}`} className="relative flex flex-col">
                        <ServiceCard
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
                            primary_media_path: item.data.primary_media_path,
                            primary_media_kind: 'image',
                            seller_name: item.data.seller_name,
                            seller_slug: item.data.seller_slug,
                            seller_verified: item.data.seller_verified,
                          }}
                        />
                        <div className="mt-1 flex items-center gap-1 text-[10px] text-muted-foreground px-2">
                          <MapPin className="size-2.5 text-primary" />
                          <span>{item.data.city || 'Nigeria'}</span>
                          {item.data.location_precision === 'approximate_city' ? (
                            <span className="text-amber-600 font-medium">(approx. city)</span>
                          ) : (
                            <span className="text-emerald-600 font-medium">(exact)</span>
                          )}
                        </div>
                      </div>
                    )
                  )}
                </div>
              ) : (
                <div className="py-12 text-center space-y-2">
                  <MapPin className="mx-auto size-8 text-muted-foreground/40" />
                  <p className="text-sm font-semibold text-foreground">
                    No commercial opportunities in this map area
                  </p>
                  <p className="text-xs text-muted-foreground max-w-sm mx-auto">
                    Pan or zoom out on the map above to discover products and services in neighboring cities.
                  </p>
                </div>
              )}
            </div>
          </div>
        )}

        {/* Automatic Scroll Sentinel */}
        <div ref={loadMoreSentinelRef} className="h-6 w-full" aria-hidden="true" />
        {isFetchingNextPage && (
          <div className="flex items-center justify-center gap-2 py-6 text-xs font-medium text-muted-foreground">
            <Loader2 className="size-4 animate-spin text-primary" />
            <span>Loading more results…</span>
          </div>
        )}
      </div>
    </main>
  );
}

/** Advanced Filters Panel used in Popover (desktop) and Sheet (mobile) */
function FilterPanel({
  search,
  currentTab,
  niches,
  categories,
  subcategories,
  onApply,
  onReset,
}: {
  search: SearchFilters;
  currentTab: DiscoveryTab;
  niches: any[];
  categories: any[];
  subcategories: any[];
  onApply: (filters: Partial<SearchFilters>) => void;
  onReset: () => void;
}) {
  const [draftCat, setDraftCat] = useState(search.category);
  const [draftSub, setDraftSub] = useState(search.sub);
  const [draftState, setDraftState] = useState(search.state);
  const [draftCity, setDraftCity] = useState(search.city);
  const [draftMinPrice, setDraftMinPrice] = useState<string>(search.min_price != null ? String(search.min_price) : '');
  const [draftMaxPrice, setDraftMaxPrice] = useState<string>(search.max_price != null ? String(search.max_price) : '');

  const productNicheIds = new Set(niches.filter((n) => n.mode === 'product').map((n) => n.id));
  const serviceNicheIds = new Set(niches.filter((n) => n.mode === 'service').map((n) => n.id));

  const eligibleCategories = categories.filter((c) => {
    if (currentTab === 'products' || currentTab === 'showrooms') return productNicheIds.has(c.niche_id);
    if (currentTab === 'services' || currentTab === 'providers') return serviceNicheIds.has(c.niche_id);
    return true;
  });

  const activeCategoryObj = draftCat ? categories.find((c) => c.slug === draftCat) : null;
  const eligibleSubcategories = activeCategoryObj
    ? subcategories.filter((s) => s.category_id === activeCategoryObj.id)
    : [];

  const handleCategoryChange = (newCat: string) => {
    setDraftCat(newCat);
    setDraftSub('');
  };

  return (
    <div className="space-y-4 text-xs">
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

      {/* Price Range (for Products) */}
      {currentTab === 'products' && (
        <div className="space-y-1.5">
          <Label className="text-xs font-bold uppercase tracking-wider text-muted-foreground">Price Range (₦)</Label>
          <div className="grid grid-cols-2 gap-2">
            <Input
              type="number"
              placeholder="Min ₦"
              value={draftMinPrice}
              onChange={(e) => setDraftMinPrice(e.target.value)}
              className="h-8 text-xs"
            />
            <Input
              type="number"
              placeholder="Max ₦"
              value={draftMaxPrice}
              onChange={(e) => setDraftMaxPrice(e.target.value)}
              className="h-8 text-xs"
            />
          </div>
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
            setDraftCat('');
            setDraftSub('');
            setDraftState('');
            setDraftCity('');
            setDraftMinPrice('');
            setDraftMaxPrice('');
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
              category: draftCat,
              sub: draftSub,
              state: draftState,
              city: draftCity,
              min_price: draftMinPrice ? Number(draftMinPrice) : undefined,
              max_price: draftMaxPrice ? Number(draftMaxPrice) : undefined,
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
