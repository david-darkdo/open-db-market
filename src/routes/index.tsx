import { z } from 'zod';
import { useEffect, useMemo, useRef } from 'react';
import { createFileRoute, stripSearchParams, useNavigate } from '@tanstack/react-router';
import { queryOptions, useInfiniteQuery, useQuery } from '@tanstack/react-query';
import { Loader2, MapPin } from 'lucide-react';
import { ListingCard } from '@/components/ListingCard';
import { ServiceCard } from '@/components/ServiceCard';
import { CategoryCarousel } from '@/components/CategoryCarousel';
import { PageErrorState, triggerPageReload } from '@/components/PageErrorState';
import { useDiscoveryLocation } from '@/lib/discovery-location';
import { buildSeoHead } from '@/lib/seo';
import { buildOrganizationJsonLd, buildWebSiteJsonLd } from '@/lib/structured-data';
import { searchListingsFn, getTaxonomyFn, getServicesMarketplaceFn } from '@/lib/public.functions';
import { getLoaderDiscoveryContextFn } from '@/lib/discovery-location.functions';

type FeedMode = 'product' | 'service';

const FEED_PAGE_SIZE = 24;

function quantizeViewerCoord(v: number | null | undefined): number | undefined {
  if (typeof v !== 'number' || !Number.isFinite(v)) return undefined;
  return Math.round(v * 10) / 10;
}

const productFeedFirstPageQuery = (
  category: string,
  sub: string,
  country: string,
  state: string,
  city: string,
  viewerCountry?: string,
  viewerState?: string,
  viewerCity?: string,
  viewerLat?: number,
  viewerLng?: number,
) =>
  queryOptions({
    queryKey: [
      'public-feed-products-first',
      category,
      sub,
      country,
      state,
      city,
      viewerCountry ?? '',
      viewerState ?? '',
      viewerCity ?? '',
      viewerLat ?? '',
      viewerLng ?? '',
    ],
    queryFn: () =>
      searchListingsFn({
        data: {
          category,
          subcategory: sub,
          country_code: country || undefined,
          state: state || undefined,
          city: city || undefined,
          viewer_country_code: viewerCountry,
          viewer_state: viewerState,
          viewer_city: viewerCity,
          user_lat: viewerLat,
          user_lng: viewerLng,
          page: 1,
          limit: FEED_PAGE_SIZE,
          seed: `feed-prod-${category || 'all'}-${sub || 'all'}-${country || viewerCountry || 'all'}`,
        },
      }),
    staleTime: 30_000,
  });

const serviceFeedFirstPageQuery = (
  category: string,
  sub: string,
  country: string,
  state: string,
  city: string,
  viewerCountry?: string,
  viewerState?: string,
  viewerCity?: string,
  viewerLat?: number,
  viewerLng?: number,
) =>
  queryOptions({
    queryKey: [
      'public-feed-services-first',
      category,
      sub,
      country,
      state,
      city,
      viewerCountry ?? '',
      viewerState ?? '',
      viewerCity ?? '',
      viewerLat ?? '',
      viewerLng ?? '',
    ],
    queryFn: () =>
      getServicesMarketplaceFn({
        data: {
          category,
          subcategory: sub,
          country_code: country || undefined,
          state: state || undefined,
          city: city || undefined,
          viewer_country_code: viewerCountry,
          viewer_state: viewerState,
          viewer_city: viewerCity,
          user_lat: viewerLat,
          user_lng: viewerLng,
          page: 1,
          limit: FEED_PAGE_SIZE,
          seed: `feed-svc-${category || 'all'}-${sub || 'all'}-${country || viewerCountry || 'all'}`,
        },
      }),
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
    <PageErrorState
      title="Could not load the marketplace feed."
      message="Check your connection and try again."
      buttonLabel="Try again"
      onReload={() => {
        if (typeof window !== 'undefined') {
          triggerPageReload();
          return;
        }
        reset();
      }}
    />
  );
}

export const Route = createFileRoute('/')({
  validateSearch: z.object({
    mode: z.enum(['product', 'service']).default('product').catch('product'),
    category: z.string().default('').catch(''),
    sub: z.string().default('').catch(''),
    country: z.string().default('').catch(''),
    state: z.string().default('').catch(''),
    city: z.string().default('').catch(''),
  }),
  // Strip default filter values so "/" is served directly (no redirect to
  // "/?mode=product&category=&sub=") and filter links stay clean.
  search: {
    middlewares: [
      stripSearchParams({
        mode: 'product' as FeedMode,
        category: '',
        sub: '',
        country: '',
        state: '',
        city: '',
      }),
    ],
  },
  loaderDeps: ({ search }) => ({
    mode: search.mode,
    category: search.category,
    sub: search.sub,
    country: search.country,
    state: search.state,
    city: search.city,
  }),
  loader: async ({ context, deps }) => {
    const [boot, taxonomy] = await Promise.all([
      context.queryClient.ensureQueryData({
        queryKey: ['discovery-bootstrap'],
        queryFn: () => getLoaderDiscoveryContextFn(),
        staleTime: 5 * 60_000,
      }),
      context.queryClient.ensureQueryData(taxonomyQuery),
    ]);

    const bootLoc = boot?.resolved?.location;
    const useLocal = Boolean(boot?.flags?.ff_geo_local_first_feed && bootLoc && bootLoc.entity_type !== 'worldwide');
    const viewerCountry = useLocal ? bootLoc?.country_code || undefined : undefined;
    const viewerState = useLocal ? bootLoc?.region_name || undefined : undefined;
    const viewerCity = useLocal ? bootLoc?.metro_city_name || bootLoc?.city_name || undefined : undefined;
    const viewerLat = useLocal ? quantizeViewerCoord(bootLoc?.latitude) : undefined;
    const viewerLng = useLocal ? quantizeViewerCoord(bootLoc?.longitude) : undefined;
    const loadedGeo = {
      country: viewerCountry ?? '',
      state: viewerState ?? '',
      city: viewerCity ?? '',
    };

    if (deps.mode === 'service') {
      const services = await context.queryClient.ensureQueryData(
        serviceFeedFirstPageQuery(
          deps.category,
          deps.sub,
          deps.country,
          deps.state,
          deps.city,
          viewerCountry,
          viewerState,
          viewerCity,
          viewerLat,
          viewerLng,
        )
      );
      return { taxonomy, mode: deps.mode, services, products: { rows: [], total: 0, hasMore: false }, loadedGeo };
    }
    const products = await context.queryClient.ensureQueryData(
      productFeedFirstPageQuery(
        deps.category,
        deps.sub,
        deps.country,
        deps.state,
        deps.city,
        viewerCountry,
        viewerState,
        viewerCity,
        viewerLat,
        viewerLng,
      )
    );
    return { taxonomy, mode: deps.mode, products, services: { items: [], total: 0, hasMore: false }, loadedGeo };
  },
  pendingComponent: HomeSkeleton,
  errorComponent: HomeError,
  notFoundComponent: () => <p className="p-10 text-center text-muted-foreground">Page not found.</p>,
  head: ({ match }) => {
    const s = match.search;
    const filtered = s.mode === 'service' || !!s.category || !!s.sub || !!s.country;
    return buildSeoHead({
      title: 'Zitro Market | Discover Products, Services & Businesses Worldwide',
      description: 'Discover products, services and trusted businesses on Zitro Market. Explore independent sellers, specialist providers and showrooms across Nigeria, Africa and worldwide.',
      // Only the unfiltered feed is canonical; filtered views stay out of the index
      // until dedicated crawlable category pages exist.
      path: '/',
      noindex: filtered,
      jsonLd: filtered ? [] : [buildWebSiteJsonLd(), buildOrganizationJsonLd()],
      follow: true,
    });
  },
  component: Home,
});

function Home() {
  const { mode, category, sub, country, state, city } = Route.useSearch();
  const loaderData = Route.useLoaderData();
  const navigate = useNavigate();
  const loadMoreSentinelRef = useRef<HTMLDivElement | null>(null);
  const { location: discLoc, flags: geoFlags } = useDiscoveryLocation();

  const useLocalFirst = geoFlags.ff_geo_local_first_feed && discLoc.entity_type !== 'worldwide';
  const viewerCountry = useLocalFirst ? discLoc.country_code || undefined : undefined;
  const viewerState = useLocalFirst ? discLoc.region_name || undefined : undefined;
  const viewerCity = useLocalFirst ? discLoc.metro_city_name || discLoc.city_name || undefined : undefined;
  const viewerLat = useLocalFirst ? quantizeViewerCoord(discLoc.latitude) : undefined;
  const viewerLng = useLocalFirst ? quantizeViewerCoord(discLoc.longitude) : undefined;
  const matchesLoadedGeo =
    Boolean(loaderData?.loadedGeo) &&
    (viewerCountry ?? '') === loaderData.loadedGeo.country &&
    (viewerState ?? '') === loaderData.loadedGeo.state &&
    (viewerCity ?? '') === loaderData.loadedGeo.city;

  const { data: taxData } = useQuery({ ...taxonomyQuery, initialData: loaderData?.taxonomy });

  const productInfinite = useInfiniteQuery({
    queryKey: [
      'public-feed-products-infinite',
      category,
      sub,
      country,
      state,
      city,
      viewerCountry ?? '',
      viewerState ?? '',
      viewerCity ?? '',
      viewerLat ?? '',
      viewerLng ?? '',
    ],
    enabled: mode === 'product',
    initialPageParam: 1,
    initialData: () =>
      mode === 'product' && matchesLoadedGeo && loaderData?.products?.rows
        ? {
            pages: [loaderData.products],
            pageParams: [1],
          }
        : undefined,
    placeholderData: (prev) =>
      prev ??
      (mode === 'product' && loaderData?.products?.rows
        ? {
            pages: [loaderData.products],
            pageParams: [1],
          }
        : undefined),
    queryFn: ({ pageParam }) =>
      searchListingsFn({
        data: {
          category,
          subcategory: sub,
          country_code: country || undefined,
          state: state || undefined,
          city: city || undefined,
          viewer_country_code: viewerCountry,
          viewer_state: viewerState,
          viewer_city: viewerCity,
          user_lat: viewerLat,
          user_lng: viewerLng,
          page: Number(pageParam) || 1,
          limit: FEED_PAGE_SIZE,
          seed: `feed-prod-${category || 'all'}-${sub || 'all'}-${country || viewerCountry || 'all'}`,
        },
      }),
    getNextPageParam: (lastPage, allPages) => {
      if ((lastPage as any)?.hasMore) {
        return allPages.length + 1;
      }
      const loadedCount = allPages.reduce((acc, p) => acc + (p?.rows?.length ?? 0), 0);
      if ((lastPage?.rows?.length ?? 0) >= FEED_PAGE_SIZE && loadedCount < (lastPage?.total ?? 0)) {
        return allPages.length + 1;
      }
      return undefined;
    },
    staleTime: 30_000,
    retry: 1,
  });

  // In the default product feed, do not even request services until every
  // product page has been consumed. This keeps the service section below the
  // true end of the product stream instead of appearing while products remain.
  const shouldLoadAppendedServices =
    mode === 'product' && !category && !sub && !productInfinite.hasNextPage;

  const serviceInfinite = useInfiniteQuery({
    queryKey: [
      'public-feed-services-infinite',
      category,
      sub,
      country,
      state,
      city,
      viewerCountry ?? '',
      viewerState ?? '',
      viewerCity ?? '',
      viewerLat ?? '',
      viewerLng ?? '',
    ],
    enabled: mode === 'service' || shouldLoadAppendedServices,
    initialPageParam: 1,
    initialData: () =>
      mode === 'service' && matchesLoadedGeo && loaderData?.services?.items
        ? {
            pages: [loaderData.services],
            pageParams: [1],
          }
        : undefined,
    placeholderData: (prev) =>
      prev ??
      (mode === 'service' && loaderData?.services?.items
        ? {
            pages: [loaderData.services],
            pageParams: [1],
          }
        : undefined),
    queryFn: ({ pageParam }) =>
      getServicesMarketplaceFn({
        data: {
          category,
          subcategory: sub,
          country_code: country || undefined,
          state: state || undefined,
          city: city || undefined,
          viewer_country_code: viewerCountry,
          viewer_state: viewerState,
          viewer_city: viewerCity,
          user_lat: viewerLat,
          user_lng: viewerLng,
          page: Number(pageParam) || 1,
          limit: FEED_PAGE_SIZE,
          seed: `feed-svc-${category || 'all'}-${sub || 'all'}-${country || viewerCountry || 'all'}`,
        },
      }),
    getNextPageParam: (lastPage, allPages) => {
      if ((lastPage as any)?.hasMore) {
        return allPages.length + 1;
      }
      const loadedCount = allPages.reduce((acc, p) => acc + (p?.items?.length ?? 0), 0);
      if ((lastPage?.items?.length ?? 0) >= FEED_PAGE_SIZE && loadedCount < (lastPage?.total ?? 0)) {
        return allPages.length + 1;
      }
      return undefined;
    },
    staleTime: 30_000,
    retry: 1,
  });

  // Deduplicated continuous stream across all loaded pages
  const productRows = useMemo(() => {
    const seen = new Set<string>();
    const list: any[] = [];
    for (const page of productInfinite.data?.pages ?? []) {
      for (const r of page?.rows ?? []) {
        const key = r.listing_id || r.slug;
        if (!key || seen.has(key)) continue;
        seen.add(key);
        list.push(r);
      }
    }
    return list;
  }, [productInfinite.data?.pages]);

  const serviceItems = useMemo(() => {
    const seen = new Set<string>();
    const list: any[] = [];
    for (const page of serviceInfinite.data?.pages ?? []) {
      for (const s of page?.items ?? []) {
        const key = s.id || s.slug;
        if (!key || seen.has(key)) continue;
        seen.add(key);
        list.push(s);
      }
    }
    return list;
  }, [serviceInfinite.data?.pages]);

  const appendServicesToProducts = mode === 'product' && !category && !sub;
  const showAppendedServices = appendServicesToProducts && !productInfinite.hasNextPage && !productInfinite.isFetchingNextPage;
  const hasNextPage = mode === 'product'
    ? productInfinite.hasNextPage || (appendServicesToProducts && serviceInfinite.hasNextPage)
    : serviceInfinite.hasNextPage;
  const isFetchingNextPage = mode === 'product'
    ? productInfinite.isFetchingNextPage || (appendServicesToProducts && !productInfinite.hasNextPage && serviceInfinite.isFetchingNextPage)
    : serviceInfinite.isFetchingNextPage;
  const fetchNextPage = () => {
    if (mode === 'service') return serviceInfinite.fetchNextPage();
    if (productInfinite.hasNextPage) return productInfinite.fetchNextPage();
    if (appendServicesToProducts && serviceInfinite.hasNextPage) return serviceInfinite.fetchNextPage();
    return Promise.resolve();
  };

  const initialFeedError = mode === 'product'
    ? productInfinite.isError && !productInfinite.data
    : serviceInfinite.isError && !serviceInfinite.data;
  const nextPageError = mode === 'product'
    ? productInfinite.isFetchNextPageError || (appendServicesToProducts && !productInfinite.hasNextPage && serviceInfinite.isFetchNextPageError)
    : serviceInfinite.isFetchNextPageError;
  const retryFeed = () => {
    if (typeof window !== 'undefined') {
      triggerPageReload();
      return;
    }
    if (mode === 'service') void serviceInfinite.refetch();
    else void productInfinite.refetch();
  };
  const retryNextPage = () => {
    if (typeof window !== 'undefined') {
      triggerPageReload();
      return;
    }
    if (mode === 'service') void serviceInfinite.fetchNextPage();
    else if (productInfinite.hasNextPage) void productInfinite.fetchNextPage();
    else if (appendServicesToProducts && serviceInfinite.hasNextPage) void serviceInfinite.fetchNextPage();
  };

  // Automatic infinite scroll observer: loads subsequent pages seamlessly as the user scrolls
  useEffect(() => {
    const sentinel = loadMoreSentinelRef.current;
    if (!sentinel || !hasNextPage || nextPageError) return;

    const observer = new IntersectionObserver(
      (entries) => {
        const first = entries[0];
        if (first?.isIntersecting && hasNextPage && !isFetchingNextPage) {
          void fetchNextPage();
        }
      },
      { rootMargin: '500px 0px' }
    );

    observer.observe(sentinel);
    return () => observer.disconnect();
  }, [hasNextPage, isFetchingNextPage, fetchNextPage, nextPageError, productRows.length, serviceItems.length]);

  const tax = taxData ?? loaderData?.taxonomy ?? { niches: [], categories: [], subcategories: [], showrooms: [] };
  const niches = Array.isArray(tax?.niches) ? tax.niches : [];
  const categories = Array.isArray(tax?.categories) ? tax.categories : [];
  const subcategories = Array.isArray(tax?.subcategories) ? tax.subcategories : [];
  const productNiches = new Set(niches.filter((n) => n && n.mode === 'product').map((n) => n.id));
  const serviceNiches = new Set(niches.filter((n) => n && n.mode === 'service').map((n) => n.id));

  const productCats = categories
    .filter((c) => c && productNiches.has(c.niche_id))
    .map((c) => ({
      name: c.name,
      slug: c.slug,
      image_path: c.image_path,
      active_count: (c as any).active_count ?? 0,
    }));

  const serviceCats = categories
    .filter((c) => c && serviceNiches.has(c.niche_id))
    .map((c) => ({
      name: c.name,
      slug: c.slug,
      image_path: c.image_path,
      active_count: (c as any).active_count ?? 0,
    }));

  // Resolved active category and children subcategories
  const activeCategoryObj = category ? categories.find((c) => c.slug === category) : null;
  const activeSubcategories = activeCategoryObj
    ? subcategories.filter((s) => s.category_id === activeCategoryObj.id)
    : [];

  const handleCategorySelect = (targetMode: FeedMode, catSlug: string) => {
    const nextCat = mode === targetMode && category === catSlug ? '' : catSlug;
    void navigate({
      to: '/',
      search: {
        mode: targetMode,
        category: nextCat,
        sub: '',
        country,
        state,
        city,
      },
    });
  };

  const handleSelectAll = (targetMode: FeedMode) => {
    void navigate({
      to: '/',
      search: {
        mode: targetMode,
        category: '',
        sub: '',
        country,
        state,
        city,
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
        country,
        state,
        city,
      },
    });
  };

  return (
    <main className="mx-auto max-w-6xl px-4 pb-12">
      {/* Brand Positioning Statement (Preserved for accessibility & SEO indexing, hidden from visible layout) */}
      <h1 className="sr-only">
        Zitro Market — A world of products, services and possibilities — discover businesses, explore showrooms and connect with independent sellers.
      </h1>

      {/* Moving Category Navigation Sections directly below header */}
      <div className="pt-1 space-y-1">
        {/* Product categories marquee: Right-to-Left (rtl) */}
        <CategoryCarousel
          allLabel="All Products"
          items={productCats}
          direction="rtl"
          selected={mode === 'product' ? category : undefined}
          onSelect={(catSlug) => handleCategorySelect('product', catSlug)}
          onSelectAll={() => handleSelectAll('product')}
          makeLink={(catSlug) => ({
            to: '/',
            search: {
              mode: 'product',
              category: mode === 'product' && category === catSlug ? '' : catSlug,
              sub: '',
              country,
              state,
              city,
            },
          })}
          allLink={{
            to: '/',
            search: { mode: 'product', category: '', sub: '', country, state, city },
          }}
          label="Product categories"
        />

        {/* Service categories marquee: Left-to-Right (ltr) */}
        <CategoryCarousel
          allLabel="All Services"
          items={serviceCats}
          direction="ltr"
          selected={mode === 'service' ? category : undefined}
          onSelect={(catSlug) => handleCategorySelect('service', catSlug)}
          onSelectAll={() => handleSelectAll('service')}
          makeLink={(catSlug) => ({
            to: '/',
            search: {
              mode: 'service',
              category: mode === 'service' && category === catSlug ? '' : catSlug,
              sub: '',
              country,
              state,
              city,
            },
          })}
          allLink={{
            to: '/',
            search: { mode: 'service', category: '', sub: '', country, state, city },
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

      {/* In-Place Marketplace Feed with Automatic Infinite Scroll */}
      <section aria-label="Marketplace feed" className="mt-4">
        {initialFeedError ? (
          <div className="py-16 text-center">
            <p className="text-sm font-semibold text-foreground">Couldn't load the marketplace feed.</p>
            <button type="button" onClick={retryFeed} className="mt-3 rounded-md bg-primary px-4 py-2 text-sm font-semibold text-primary-foreground">Tap to reload</button>
          </div>
        ) : mode === 'product' ? (
          <>
            <div className="grid grid-cols-2 gap-3 md:grid-cols-4">
              {productRows.map((l: any) => (
                <ListingCard key={l.listing_id ?? l.slug} l={l} />
              ))}
            </div>
            {!productRows.length && !productInfinite.isLoading && (
              <p className="py-16 text-center text-sm text-muted-foreground">
                {category
                  ? 'No published products in this selection yet.'
                  : 'No published products yet. Verified sellers can publish products from the seller studio.'}
              </p>
            )}
            {showAppendedServices && serviceItems.length > 0 && (
              <section aria-label="All Services" className="mt-6 border-t border-border/70 pt-4">
                <h2 className="mb-3 text-sm font-bold text-foreground">All Services</h2>
                <div className="grid grid-cols-2 gap-3 md:grid-cols-4">
                  {serviceItems.map((s: any) => {
                    const primaryMedia = s.service_media?.[0]?.media;
                    const primaryMediaPath = s.primary_media_path ?? s.primary_path ?? s.media_path ?? primaryMedia?.storage_path ?? null;
                    const primaryMediaKind = s.primary_media_kind ?? primaryMedia?.kind ?? 'image';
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
                          primary_media_path: primaryMediaPath,
                          primary_media_kind: primaryMediaKind,
                          category_name: s.category?.name ?? null,
                          seller_id: s.seller_id,
                          seller_name: store?.display_name ?? null,
                          seller_slug: store?.slug ?? null,
                          seller_avatar_path: store?.avatar?.storage_path ?? null,
                          seller_verified: seller?.is_verified ?? null,
                          seller_whatsapp: seller?.whatsapp_e164 ?? null,
                          seller_plan_name: s.seller_plan_name ?? null,
                          seller_plan_icon_key: s.seller_plan_icon_key ?? null,
                        }}
                      />
                    );
                  })}
                </div>
              </section>
            )}
          </>
        ) : (
          <>
            <div className="grid grid-cols-2 gap-3 md:grid-cols-4">
              {serviceItems.map((s: any) => {
                const primaryMedia = s.service_media?.[0]?.media;
                // Discovery RPC rows expose flattened media fields; legacy rows expose nested service_media.
                const primaryMediaPath = s.primary_media_path ?? s.primary_path ?? s.media_path ?? primaryMedia?.storage_path ?? null;
                const primaryMediaKind = s.primary_media_kind ?? primaryMedia?.kind ?? 'image';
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
                      primary_media_path: primaryMediaPath,
                      primary_media_kind: primaryMediaKind,
                      category_name: s.category?.name ?? null,
                      seller_id: s.seller_id,
                      seller_name: store?.display_name ?? null,
                      seller_slug: store?.slug ?? null,
                      seller_avatar_path: store?.avatar?.storage_path ?? null,
                      seller_verified: seller?.is_verified ?? null,
                      seller_whatsapp: seller?.whatsapp_e164 ?? null,
                      seller_plan_name: s.seller_plan_name ?? null,
                      seller_plan_icon_key: s.seller_plan_icon_key ?? null,
                    }}
                  />
                );
              })}
            </div>
            {!serviceItems.length && !serviceInfinite.isLoading && (
              <p className="py-16 text-center text-sm text-muted-foreground">
                {category
                  ? 'No published services in this discipline yet.'
                  : 'No published services yet. Trade professionals can publish offerings from the seller studio.'}
              </p>
            )}
          </>
        )}

        {/* Automatic scroll sentinel */}
        <div ref={loadMoreSentinelRef} className="h-6 w-full" aria-hidden="true" />
        {nextPageError && (
          <div className="flex flex-col items-center gap-2 py-5 text-center">
            <p className="text-sm text-muted-foreground">Couldn't load more listings.</p>
            <button type="button" onClick={retryNextPage} className="rounded-md border px-4 py-2 text-sm font-semibold text-foreground">Tap to reload</button>
          </div>
        )}
        {isFetchingNextPage && (
          <div className="flex items-center justify-center gap-2 py-6 text-xs font-medium text-muted-foreground">
            <Loader2 className="size-4 animate-spin text-primary" />
            <span>Loading more marketplace offerings…</span>
          </div>
        )}
      </section>

    </main>
  );
}
