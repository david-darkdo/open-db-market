import { z } from 'zod';
import { useEffect, useMemo, useRef, useState } from 'react';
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
import {
  getServicesMarketplaceFn,
  getTaxonomyFn,
  searchListingsFn,
} from '@/lib/public.functions';
import { normalizeMarketplaceSearchQuery } from '@/lib/discovery';
import {
  searchProductsV2Fn,
  searchServicesV2Fn,
  searchProvidersV2Fn,
  searchShowroomsV2Fn,
  searchLocationFeedV2Fn,
  logSearchEventFn,
  listCountriesFn,
  listRegionsFn,
  searchLocationsFn,
  type ProductV2Item,
  type ServiceV2Item,
  type ProviderV2Item,
  type ShowroomV2Item,
  type LocationFeedV2Item,
} from '@/lib/search.functions';
import { pageHead } from '@/lib/seo';
import { trackSearchResultClick } from '@/lib/telemetry';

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
  tab?: DiscoveryTab;
  category: string;
  sub: string;
  country?: string;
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

const defaultProductsFirstPageQuery = (category: string, sub: string, country: string, state: string, city: string) =>
  queryOptions({
    queryKey: ['default-search-products-first', category, sub, country, state, city],
    queryFn: () =>
      searchListingsFn({
        data: {
          q: '',
          category,
          subcategory: sub,
          country_code: country || undefined,
          state,
          city,
          kind: 'product',
          page: 1,
          limit: SEARCH_PAGE_SIZE,
          seed: `default-prod-${category || 'all'}-${sub || 'all'}`,
        },
      }),
    staleTime: 30_000,
  });

const defaultServicesFirstPageQuery = (category: string, sub: string, country: string, state: string, city: string) =>
  queryOptions({
    queryKey: ['default-search-services-first', category, sub, country, state, city],
    queryFn: () =>
      getServicesMarketplaceFn({
        data: {
          q: '',
          category,
          subcategory: sub,
          country_code: country || undefined,
          state,
          city,
          page: 1,
          limit: SEARCH_PAGE_SIZE,
          seed: `default-svc-${category || 'all'}-${sub || 'all'}`,
        },
      }),
    staleTime: 30_000,
  });

export const Route = createFileRoute('/search')({
  validateSearch: z.object({
    q: z.string().default('').catch(''),
    tab: z.enum(['products', 'services', 'providers', 'showrooms', 'location']).optional().catch(undefined),
    type: z.enum(['all', 'products', 'services']).optional().catch(undefined),
    category: z.string().default('').catch(''),
    sub: z.string().default('').catch(''),
    country: z.string().default('').catch(''),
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
        category: '',
        sub: '',
        country: '',
        state: '',
        city: '',
      }),
    ],
  },
  loaderDeps: ({ search: { niche: _niche, scope: _scope, type: legacyType, tab, ...rest } }) => {
    return { ...rest, tab: tab || (legacyType === 'services' ? 'services' : undefined) } as SearchFilters;
  },
  loader: async ({ context, deps }) => {
    const taxonomyPromise = context.queryClient.ensureQueryData(taxonomyQuery);
    const hasQuery = Boolean(deps.q && deps.q.trim().length > 0);

    const productsPromise = !hasQuery
      ? context.queryClient.ensureQueryData(
          defaultProductsFirstPageQuery(deps.category, deps.sub, deps.country || '', deps.state, deps.city)
        )
      : Promise.resolve({ rows: [], total: 0, hasMore: false });

    const servicesPromise = !hasQuery
      ? context.queryClient.ensureQueryData(
          defaultServicesFirstPageQuery(deps.category, deps.sub, deps.country || '', deps.state, deps.city)
        )
      : Promise.resolve({ items: [], total: 0, hasMore: false });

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

  // STATE DETERMINATION:
  // State 1: Default Search Experience (No submitted keyword and no explicit tab)
  // State 2: Structured Search Results Experience (Keyword submitted OR explicit tab requested)
  const hasSubmittedQuery = Boolean(search.q && search.q.trim().length > 0);
  const currentTab: DiscoveryTab = search.tab || 'products';
  const isTabExplicit = Boolean(search.tab && search.tab !== 'products') || currentTab === 'location';
  const showStructuredTabs = hasSubmittedQuery || isTabExplicit;

  const [draftQuery, setDraftQuery] = useState(search.q);
  const [desktopFilterOpen, setDesktopFilterOpen] = useState(false);
  const [mobileFilterOpen, setMobileFilterOpen] = useState(false);
  const [lastSearchEventId, setLastSearchEventId] = useState<string | null>(null);

  // Viewport bounds for map-led location discovery
  const [mapBounds, setMapBounds] = useState<MapBounds | null>(null);
  const [viewerLocation, setViewerLocation] = useState<{ latitude: number; longitude: number } | null>(null);
  const [nearbyRadiusKm, setNearbyRadiusKm] = useState<number | null>(null);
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
  // STATE 1: DEFAULT MIXED DISCOVERY FEED QUERIES (when no keyword submitted)
  // ============================================================================
  const defaultProductsInfinite = useInfiniteQuery({
    queryKey: ['default-search-products-infinite', search.category, search.sub, search.country, search.state, search.city],
    enabled: !hasSubmittedQuery,
    initialPageParam: 1,
    initialData: () =>
      !hasSubmittedQuery && loaderData?.firstProducts?.rows
        ? {
            pages: [loaderData.firstProducts],
            pageParams: [1],
          }
        : undefined,
    queryFn: ({ pageParam }) =>
      searchListingsFn({
        data: {
          q: '',
          category: search.category,
          subcategory: search.sub,
          country_code: search.country || undefined,
          state: search.state,
          city: search.city,
          kind: 'product',
          page: Number(pageParam) || 1,
          limit: SEARCH_PAGE_SIZE,
          seed: `default-prod-${search.category || 'all'}-${search.sub || 'all'}`,
        },
      }),
    getNextPageParam: (lastPage, allPages) => {
      if ((lastPage as any)?.hasMore) return allPages.length + 1;
      const loadedCount = allPages.reduce((acc, p) => acc + (p?.rows?.length ?? 0), 0);
      if ((lastPage?.rows?.length ?? 0) >= SEARCH_PAGE_SIZE && loadedCount < (lastPage?.total ?? 0)) {
        return allPages.length + 1;
      }
      return undefined;
    },
    staleTime: 30_000,
  });

  const defaultServicesInfinite = useInfiniteQuery({
    queryKey: ['default-search-services-infinite', search.category, search.sub, search.country, search.state, search.city],
    enabled: !hasSubmittedQuery,
    initialPageParam: 1,
    initialData: () =>
      !hasSubmittedQuery && loaderData?.firstServices?.items
        ? {
            pages: [loaderData.firstServices],
            pageParams: [1],
          }
        : undefined,
    queryFn: ({ pageParam }) =>
      getServicesMarketplaceFn({
        data: {
          q: '',
          category: search.category,
          subcategory: search.sub,
          country_code: search.country || undefined,
          state: search.state,
          city: search.city,
          page: Number(pageParam) || 1,
          limit: SEARCH_PAGE_SIZE,
          seed: `default-svc-${search.category || 'all'}-${search.sub || 'all'}`,
        },
      }),
    getNextPageParam: (lastPage, allPages) => {
      if ((lastPage as any)?.hasMore) return allPages.length + 1;
      const loadedCount = allPages.reduce((acc, p) => acc + (p?.items?.length ?? 0), 0);
      if ((lastPage?.items?.length ?? 0) >= SEARCH_PAGE_SIZE && loadedCount < (lastPage?.total ?? 0)) {
        return allPages.length + 1;
      }
      return undefined;
    },
    staleTime: 30_000,
  });

  // ============================================================================
  // STATE 2: STRUCTURED SEARCH RESULTS QUERIES (when keyword submitted)
  // ============================================================================

  // 1. PRODUCTS (V2)
  const productsQuery = useInfiniteQuery({
    queryKey: ['v2-products', search.q, search.category, search.sub, search.country, search.state, search.city, search.min_price, search.max_price],
    enabled: showStructuredTabs && currentTab === 'products',
    initialPageParam: 1,
    queryFn: ({ pageParam }) =>
      searchProductsV2Fn({
        data: {
          q: search.q,
          category: search.category,
          subcategory: search.sub,
          countryCode: search.country || undefined,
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

  // 2. SERVICES (V2)
  const servicesQuery = useInfiniteQuery({
    queryKey: ['v2-services', search.q, search.category, search.sub, search.country, search.state, search.city],
    enabled: showStructuredTabs && currentTab === 'services',
    initialPageParam: 1,
    queryFn: ({ pageParam }) =>
      searchServicesV2Fn({
        data: {
          q: search.q,
          category: search.category,
          subcategory: search.sub,
          countryCode: search.country || undefined,
          state: search.state,
          city: search.city,
          page: Number(pageParam) || 1,
          limit: SEARCH_PAGE_SIZE,
        },
      }),
    getNextPageParam: (lastPage, allPages) => (lastPage?.hasMore ? allPages.length + 1 : undefined),
    staleTime: 30_000,
  });

  // 3. SERVICE PROVIDERS (V2)
  const providersQuery = useInfiniteQuery({
    queryKey: ['v2-providers', search.q, search.country, search.state, search.city],
    enabled: showStructuredTabs && currentTab === 'providers',
    initialPageParam: 1,
    queryFn: ({ pageParam }) =>
      searchProvidersV2Fn({
        data: {
          q: search.q,
          countryCode: search.country || undefined,
          state: search.state,
          city: search.city,
          page: Number(pageParam) || 1,
          limit: SEARCH_PAGE_SIZE,
        },
      }),
    getNextPageParam: (lastPage, allPages) => (lastPage?.hasMore ? allPages.length + 1 : undefined),
    staleTime: 30_000,
  });

  // 4. PRODUCT SHOWROOMS (V2)
  const showroomsQuery = useInfiniteQuery({
    queryKey: ['v2-showrooms', search.q, search.country, search.state, search.city],
    enabled: showStructuredTabs && currentTab === 'showrooms',
    initialPageParam: 1,
    queryFn: ({ pageParam }) =>
      searchShowroomsV2Fn({
        data: {
          q: search.q,
          countryCode: search.country || undefined,
          state: search.state,
          city: search.city,
          page: Number(pageParam) || 1,
          limit: SEARCH_PAGE_SIZE,
        },
      }),
    getNextPageParam: (lastPage, allPages) => (lastPage?.hasMore ? allPages.length + 1 : undefined),
    staleTime: 30_000,
  });

  // 5. LOCATION VIEWPORT FEED (V2)
  const locationFeedQuery = useInfiniteQuery({
    queryKey: [
      'v2-location-feed',
      search.q,
      search.category,
      search.city,
      search.state,
      search.country,
      viewerLocation?.latitude,
      viewerLocation?.longitude,
      nearbyRadiusKm,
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
          city: search.city || undefined,
          state: search.state || undefined,
          countryCode: search.country || undefined,
          viewerLat: viewerLocation?.latitude,
          viewerLng: viewerLocation?.longitude,
          radiusKm: nearbyRadiusKm ?? undefined,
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

  // ============================================================================
  // FLATTENED DATA STREAMS
  // ============================================================================

  // State 1: Interleaved default mixed stream (3 products : 1 service)
  type MixedResult =
    | { kind: 'product'; data: any }
    | { kind: 'service'; data: any };

  const mixedStream = useMemo<MixedResult[]>(() => {
    if (!showStructuredTabs) {
      const pRows = defaultProductsInfinite.data?.pages.flatMap((p) => p?.rows ?? []) ?? [];
      const sRows = defaultServicesInfinite.data?.pages.flatMap((p) => p?.items ?? []) ?? [];
      const result: MixedResult[] = [];
      let pIdx = 0;
      let sIdx = 0;
      while (pIdx < pRows.length || sIdx < sRows.length) {
        for (let i = 0; i < 3 && pIdx < pRows.length; i++) {
          result.push({ kind: 'product', data: pRows[pIdx++] });
        }
        if (sIdx < sRows.length) {
          result.push({ kind: 'service', data: sRows[sIdx++] });
        }
      }
      return result;
    }
    return [];
  }, [showStructuredTabs, defaultProductsInfinite.data?.pages, defaultServicesInfinite.data?.pages]);

  // State 2: Flattened entities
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

  // Location Tab mixed stream
  const locationMixedStream = useMemo<MixedResult[]>(() => {
    return locationItems.map((item) => ({
      kind: item.entity_type === 'product' ? ('product' as const) : ('service' as const),
      data: item,
    }));
  }, [locationItems]);

  // Telemetry: Logs searches when a submitted keyword search settles
  useEffect(() => {
    if (!hasSubmittedQuery) return;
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
      }).then((res) => {
        if (res?.ok && res.id) {
          setLastSearchEventId(res.id);
        }
      });
    }, 600);

    return () => clearTimeout(timer);
  }, [hasSubmittedQuery, search.q, currentTab, productItems.length, serviceItems.length, providerItems.length, showroomItems.length, locationItems.length, search.city]);

  // Pagination helpers
  const activeQuery = showStructuredTabs
    ? currentTab === 'products'
      ? productsQuery
      : currentTab === 'services'
      ? servicesQuery
      : currentTab === 'providers'
      ? providersQuery
      : currentTab === 'showrooms'
      ? showroomsQuery
      : locationFeedQuery
    : null;

  const hasNextPage = showStructuredTabs
    ? Boolean(activeQuery?.hasNextPage)
    : Boolean(defaultProductsInfinite.hasNextPage || defaultServicesInfinite.hasNextPage);

  const isFetchingNextPage = showStructuredTabs
    ? Boolean(activeQuery?.isFetchingNextPage)
    : Boolean(defaultProductsInfinite.isFetchingNextPage || defaultServicesInfinite.isFetchingNextPage);

  const isLoading = showStructuredTabs
    ? Boolean(activeQuery?.isLoading)
    : Boolean(defaultProductsInfinite.isLoading && defaultServicesInfinite.isLoading);

  // Infinite scroll observer
  useEffect(() => {
    const sentinel = loadMoreSentinelRef.current;
    if (!sentinel || !hasNextPage) return;

    const observer = new IntersectionObserver(
      (entries) => {
        const first = entries[0];
        if (first?.isIntersecting && !isFetchingNextPage) {
          if (showStructuredTabs && activeQuery) {
            void activeQuery.fetchNextPage();
          } else if (!hasSubmittedQuery) {
            if (defaultProductsInfinite.hasNextPage) void defaultProductsInfinite.fetchNextPage();
            if (defaultServicesInfinite.hasNextPage) void defaultServicesInfinite.fetchNextPage();
          }
        }
      },
      { rootMargin: '500px 0px' }
    );

    observer.observe(sentinel);
    return () => observer.disconnect();
  }, [hasNextPage, isFetchingNextPage, hasSubmittedQuery, activeQuery, defaultProductsInfinite, defaultServicesInfinite]);

  const normalizedQueryInfo = useMemo(() => {
    if (!search.q?.trim()) return null;
    return normalizeMarketplaceSearchQuery(search.q);
  }, [search.q]);

  // Submitting Search: Inactive tab resets to inferred or 'products' on fresh keyword submission
  const handleSearchSubmit = (e: React.FormEvent) => {
    e.preventDefault();
    const cleanQ = draftQuery.trim();
    if (!cleanQ) {
      void navigate({
        to: '/search',
        search: () => ({ q: '', tab: undefined, category: '', sub: '', country: '', state: '', city: '' }),
      });
      return;
    }
    const norm = normalizeMarketplaceSearchQuery(cleanQ);
    const targetTab: DiscoveryTab = norm.inferredEntityTab || 'products';
    void navigate({
      to: '/search',
      search: (prev) => ({
        ...prev,
        q: cleanQ,
        tab: targetTab, // fresh keyword search defaults to tab: 'products'
        country: norm.parsedLocationHint?.countryCode || prev.country || '',
        city: norm.parsedLocationHint?.cityName || prev.city || '',
        type: undefined,
      }),
    });
  };

  // Clearing Search: Returns to default mixed discovery feed, removes tabs & stale map bounds
  const handleClearSearch = () => {
    setDraftQuery('');
    setMapBounds(null);
    void navigate({
      to: '/search',
      search: (prev) => ({
        ...prev,
        q: '',
        tab: undefined,
        type: undefined,
      }),
    });
  };

  // Tab Selection: Keeps submitted keyword and applicable filters
  const handleSelectTab = (tabId: DiscoveryTab) => {
    void navigate({
      to: '/search',
      search: (prev) => ({
        ...prev,
        tab: tabId,
        type: undefined,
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
        tab: hasSubmittedQuery ? currentTab : undefined,
        category: '',
        sub: '',
        country: '',
        state: '',
        city: '',
      }),
    });
  };

  const activeFiltersCount =
    (search.category ? 1 : 0) +
    (search.sub ? 1 : 0) +
    (search.country ? 1 : 0) +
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
              onClick={handleClearSearch}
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

      {/* STATE 2 ONLY: 5 Distinct Discovery Horizontal Tabs (visible on keyword search or explicit tab selection) */}
      {/* {hasSubmittedQuery && ( */}
      {showStructuredTabs && (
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
      )}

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

          {search.country && (
            <button
              type="button"
              onClick={() => handleApplyFilters({ country: '' })}
              className="inline-flex items-center gap-1 rounded-full bg-secondary px-2.5 py-1 font-semibold text-foreground hover:bg-secondary/80"
            >
              Country: {search.country}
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

      {/* Natural Language Query Location Override Chip */}
      {hasSubmittedQuery && normalizedQueryInfo?.parsedLocationHint && (
        <div className="mt-3 flex items-center gap-2 rounded-lg border border-primary/25 bg-primary/5 px-3 py-2 text-xs">
          <MapPin className="size-3.5 text-primary shrink-0" />
          <span className="text-muted-foreground">Location from query:</span>
          <span className="font-semibold text-foreground">
            {normalizedQueryInfo.parsedLocationHint.cityName
              ? `${normalizedQueryInfo.parsedLocationHint.cityName}, ${normalizedQueryInfo.parsedLocationHint.countryName}`
              : normalizedQueryInfo.parsedLocationHint.countryName}
          </span>
          <span className="text-[10px] text-muted-foreground hidden sm:inline">(prioritizing query location)</span>
          <button
            type="button"
            onClick={() => {
              void navigate({
                to: '/search',
                search: (prev) => ({
                  ...prev,
                  q: normalizedQueryInfo.cleanedQuery,
                  country: '',
                  city: '',
                }),
              });
            }}
            className="ml-auto inline-flex items-center gap-1 rounded px-2 py-0.5 text-[10px] font-medium text-muted-foreground hover:bg-muted hover:text-foreground"
          >
            <X className="size-3" />
            <span>Clear location override</span>
          </button>
        </div>
      )}

      {/* ==================================================================== */}
      {/* STATE 1: DEFAULT SEARCH EXPERIENCE (NO KEYWORD & NO EXPLICIT TAB)     */}
      {/* Renders the existing mixed product-and-service discovery feed        */}
      {/* ==================================================================== */}
      {/* !hasSubmittedQuery */}
      {!showStructuredTabs && (
        <div className="mt-5 space-y-6">
          {isLoading && mixedStream.length === 0 ? (
            <div className="grid grid-cols-2 gap-3 md:grid-cols-4">
              {Array.from({ length: 8 }).map((_, i) => (
                <div key={i} className="aspect-square animate-pulse rounded-2xl bg-muted" />
              ))}
            </div>
          ) : (
            <div className="grid grid-cols-2 gap-3 md:grid-cols-4">
              {mixedStream.map((item, idx) =>
                item.kind === 'product' ? (
                  <ListingCard 
                    key={`p-${item.data.listing_id || item.data.id}`} 
                    l={item.data} 
                    onSelect={() => trackSearchResultClick({ searchEventId: lastSearchEventId, entityId: (item.data.id || item.data.listing_id)!, entityType: 'product', rankPosition: idx + 1, sourceComponent: 'search_mixed' })} 
                  />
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
                      primary_media_path: item.data.primary_media_path ?? item.data.primary_path ?? item.data.media_path ?? item.data.service_media?.[0]?.media?.storage_path ?? null,
                      primary_media_kind: item.data.primary_media_kind ?? item.data.service_media?.[0]?.media?.kind ?? 'image',
                      category_name: item.data.category?.name ?? null,
                      seller_id: item.data.seller_id,
                      seller_name: item.data.store?.display_name ?? null,
                      seller_slug: item.data.store?.slug ?? null,
                      seller_avatar_path: item.data.store?.avatar?.storage_path ?? null,
                      seller_verified: item.data.seller?.is_verified ?? null,
                      seller_whatsapp: item.data.seller?.whatsapp_e164 ?? null,
                    }}
                    onSelect={() => trackSearchResultClick({ searchEventId: lastSearchEventId, entityId: item.data.id, entityType: 'service', rankPosition: idx + 1, sourceComponent: 'search_mixed' })}
                  />
                )
              )}
            </div>
          )}
        </div>
      )}

      {/* ==================================================================== */}
      {/* STATE 2: SEARCH RESULTS & STRUCTURED TAB DISCOVERY                   */}
      {/* ==================================================================== */}
      {showStructuredTabs && (
        <div className="mt-5 space-y-6">
          {/* TAB 1: PRODUCTS */}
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
                  {productItems.map((p, idx) => (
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
                        onSelect={() => trackSearchResultClick({ searchEventId: lastSearchEventId, entityId: p.id, entityType: 'product', rankPosition: idx + 1, sourceComponent: 'search_products_tab' })}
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
                    No products found for "{search.q}"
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

          {/* TAB 2: SERVICES */}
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
                  {serviceItems.map((s, idx) => (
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
                          seller_id: (s as any).seller_id,
                          seller_name: s.seller_name,
                          seller_slug: s.seller_slug,
                          seller_verified: s.seller_verified,
                        }}
                        onSelect={() => trackSearchResultClick({ searchEventId: lastSearchEventId, entityId: s.id, entityType: 'service', rankPosition: idx + 1, sourceComponent: 'search_services_tab' })}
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
                    No services found for "{search.q}"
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

          {/* TAB 3: SERVICE PROVIDERS */}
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
                  {providerItems.map((p, idx) => (
                    <ProviderCard key={p.seller_id} provider={p} onSelect={() => trackSearchResultClick({ searchEventId: lastSearchEventId, entityId: p.seller_id, entityType: 'showroom', rankPosition: idx + 1, sourceComponent: 'search_providers_tab' })} />
                  ))}
                </div>
              ) : (
                <div className="py-16 text-center space-y-3">
                  <Briefcase className="mx-auto size-10 text-muted-foreground/40" />
                  <p className="text-base font-semibold text-foreground">
                    No service providers found for "{search.q}"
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

          {/* TAB 4: PRODUCT SHOWROOMS */}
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
                  {showroomItems.map((sh, idx) => (
                    <ShowroomCard key={sh.storefront_id} showroom={sh} onSelect={() => trackSearchResultClick({ searchEventId: lastSearchEventId, entityId: sh.storefront_id, entityType: 'showroom', rankPosition: idx + 1, sourceComponent: 'search_showrooms_tab' })} />
                  ))}
                </div>
              ) : (
                <div className="py-16 text-center space-y-3">
                  <Store className="mx-auto size-10 text-muted-foreground/40" />
                  <p className="text-base font-semibold text-foreground">
                    No product showrooms found for "{search.q}"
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

          {/* TAB 5: LOCATION (Interactive Map Hero + Nearby Mixed Feed) */}
          {currentTab === 'location' && (
            <div className="space-y-6">
              {/* Interactive Vector Map Hero */}
              <div className="space-y-2">
                <div className="flex items-center justify-between">
                  <h2 className="text-sm font-bold flex items-center gap-1.5 text-foreground">
                    <MapPin className="size-4 text-primary" />
                    <span>Geographic Discovery Area</span>
                  </h2>
                  <div className="flex items-center gap-2">
                    <span className="text-xs text-muted-foreground">
                      {locationItems.length} result{locationItems.length === 1 ? '' : 's'} in visible map
                    </span>
                    <select aria-label="Nearby distance filter" className="h-8 rounded-md border bg-background px-2 text-xs" value={nearbyRadiusKm ?? ''} disabled={!viewerLocation} onChange={(e) => setNearbyRadiusKm(e.target.value ? Number(e.target.value) : null)}>
                      <option value="">Any visible distance</option>
                      {[1,5,10,25,50,100].map((km) => <option key={km} value={km}>Within {km} km</option>)}
                    </select>
                  </div>
                </div>
                {!viewerLocation && <p className="mt-1 text-[11px] text-muted-foreground">Use My Location on the map to enable distance-based nearby filters.</p>}

                <MarketplaceMap
                  items={locationItems}
                  selectedId={selectedMapId}
                  onSelectItem={(item) => setSelectedMapId(item.id)}
                  onViewportChange={setMapBounds}
                  onUserLocation={setViewerLocation}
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
                    {locationMixedStream.map((item, idx) =>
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
                              primary_path: item.data.primary_media_path ?? (item.data as any).primary_path,
                              primary_media_path: item.data.primary_media_path ?? (item.data as any).primary_path,
                              seller_name: item.data.seller_name,
                              seller_slug: item.data.seller_slug,
                              seller_verified: item.data.seller_verified,
                            }}
                            onSelect={() => trackSearchResultClick({ searchEventId: lastSearchEventId, entityId: item.data.id, entityType: item.kind === 'product' ? 'product' : 'service', rankPosition: idx + 1, sourceComponent: 'search_location_feed' })}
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
                            onSelect={() => trackSearchResultClick({ searchEventId: lastSearchEventId, entityId: item.data.id, entityType: 'service', rankPosition: idx + 1, sourceComponent: 'search_location_feed' })}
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
  const [draftCountry, setDraftCountry] = useState(search.country || 'NG');
  const [draftState, setDraftState] = useState(search.state);
  const [draftCity, setDraftCity] = useState(search.city);
  const [citySuggestions, setCitySuggestions] = useState<any[]>([]);
  const [draftMinPrice, setDraftMinPrice] = useState<string>(search.min_price != null ? String(search.min_price) : '');
  const [draftMaxPrice, setDraftMaxPrice] = useState<string>(search.max_price != null ? String(search.max_price) : '');

  const { data: countriesData } = useQuery({
    queryKey: ['filter-countries'],
    queryFn: () => listCountriesFn(),
    staleTime: 10 * 60_000,
  });

  const { data: regionsData } = useQuery({
    queryKey: ['filter-regions', draftCountry],
    queryFn: () => listRegionsFn({ data: { countryCode: draftCountry } }),
    staleTime: 10 * 60_000,
  });

  const handleCitySearch = async (val: string) => {
    setDraftCity(val);
    if (val.trim().length >= 2) {
      try {
        const res = await searchLocationsFn({
          data: { query: val.trim(), countryCode: draftCountry || undefined, limit: 6 },
        });
        setCitySuggestions(res.items || []);
      } catch {
        setCitySuggestions([]);
      }
    } else {
      setCitySuggestions([]);
    }
  };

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
        <div className="flex items-center justify-between">
          <Label className="text-xs font-bold uppercase tracking-wider text-muted-foreground">Location</Label>
          <span className="text-[10px] text-muted-foreground">Country · State · City / LGA</span>
        </div>
        <div className="space-y-2">
          {/* Country Selector */}
          <select
            value={draftCountry}
            onChange={(e) => {
              setDraftCountry(e.target.value);
              setDraftState('');
              setDraftCity('');
              setCitySuggestions([]);
            }}
            className="w-full rounded-lg border bg-background px-2.5 py-1.5 text-xs outline-none focus:border-primary"
          >
            {countriesData?.countries?.map((c: any) => (
              <option key={c.code} value={c.code}>
                {c.name} ({c.code}){c.dialing_code ? ` · ${c.dialing_code}` : ''}
              </option>
            ))}
          </select>

          <div className="grid grid-cols-2 gap-2">
            {/* Region / State Selector */}
            <div>
              <select
                value={draftState}
                onChange={(e) => setDraftState(e.target.value)}
                className="w-full rounded-lg border bg-background px-2.5 py-1.5 text-xs outline-none focus:border-primary"
              >
                <option value="">All States / Regions</option>
                {regionsData?.regions?.map((st: any) => (
                  <option key={st.id} value={st.name}>
                    {st.name}
                  </option>
                ))}
              </select>
            </div>

            {/* City / LGA with live suggestions */}
            <div className="relative">
              <Input
                value={draftCity}
                onChange={(e) => void handleCitySearch(e.target.value)}
                placeholder="City or LGA (e.g. Ikeja, Bwari)"
                className="h-8 text-xs"
              />
              {citySuggestions.length > 0 && (
                <div className="absolute top-9 left-0 right-0 z-50 rounded-lg border bg-card p-1 shadow-lg space-y-0.5 max-h-48 overflow-y-auto">
                  {citySuggestions.map((item) => (
                    <button
                      key={item.id + item.location_type}
                      type="button"
                      className="w-full text-left px-2 py-1.5 rounded hover:bg-muted text-[11px] flex items-center justify-between"
                      onClick={() => {
                        setDraftCity(item.name);
                        if (item.region_name) setDraftState(item.region_name);
                        if (item.country_code) setDraftCountry(item.country_code);
                        setCitySuggestions([]);
                      }}
                    >
                      <span className="font-medium text-foreground truncate">{item.display_name}</span>
                      <span className="shrink-0 text-[9px] uppercase px-1 py-0.5 rounded bg-secondary font-mono text-muted-foreground ml-1">
                        {item.location_type}
                      </span>
                    </button>
                  ))}
                </div>
              )}
            </div>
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
            setDraftCountry('NG');
            setDraftState('');
            setDraftCity('');
            setCitySuggestions([]);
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
              country: draftCountry,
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
