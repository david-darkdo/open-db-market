import { z } from 'zod';
import { useEffect, useMemo, useRef, useState } from 'react';
import { createFileRoute, Link, useNavigate, stripSearchParams } from '@tanstack/react-router';
import { queryOptions, useInfiniteQuery, useSuspenseQuery } from '@tanstack/react-query';
import {
  Briefcase,
  Loader2,
  MapPin,
  Plus,
  Search,
  Sparkles,
  Store,
  Wrench,
  X,
} from 'lucide-react';
import { Button } from '@/components/ui/button';
import { Input } from '@/components/ui/input';
import { ServiceCard } from '@/components/ServiceCard';
import { PageErrorState } from '@/components/PageErrorState';
import { getServicesMarketplaceFn, getTaxonomyFn } from '@/lib/public.functions';
import { buildSeoHead } from '@/lib/seo';
import { buildBreadcrumbJsonLd, buildOrganizationJsonLd } from '@/lib/structured-data';

const SERVICES_PAGE_SIZE = 24;

const servicesMarketplaceFirstPageQuery = (q: string, category: string, subcategory: string, city: string) =>
  queryOptions({
    queryKey: ['services-marketplace-first', q, category, subcategory, city],
    queryFn: () =>
      getServicesMarketplaceFn({
        data: {
          q,
          category,
          subcategory,
          city,
          page: 1,
          limit: SERVICES_PAGE_SIZE,
          seed: `services-page-${q || 'all'}-${category || 'all'}-${subcategory || 'all'}`,
        },
      }),
    staleTime: 30_000,
  });

const taxonomyQuery = queryOptions({
  queryKey: ['taxonomy'],
  queryFn: () => getTaxonomyFn(),
  staleTime: 5 * 60_000,
});

export const Route = createFileRoute('/services')({
  validateSearch: z.object({
    q: z.string().default('').catch(''),
    category: z.string().default('').catch(''),
    subcategory: z.string().default('').catch(''),
    city: z.string().default('').catch(''),
  }),
  search: { middlewares: [stripSearchParams({ q: '', category: '', subcategory: '', city: '' })] },
  loaderDeps: ({ search }) => search,
  loader: async ({ context, deps }) => {
    const [firstPage, taxonomy] = await Promise.all([
      context.queryClient.ensureQueryData(
        servicesMarketplaceFirstPageQuery(deps.q, deps.category, deps.subcategory, deps.city)
      ),
      context.queryClient.ensureQueryData(taxonomyQuery),
    ]);
    return { firstPage, taxonomy };
  },
  head: ({ match }) => {
    const s = match.search;
    const filtered = Boolean(s.q || s.category || s.subcategory || s.city);
    const b = buildBreadcrumbJsonLd([
      { name: 'Home', path: '/' },
      { name: 'Services', path: '/services' },
    ]);
    return buildSeoHead({
      title: 'Service Providers & Artisans — Zitro Market',
      description:
        'Hire verified tilers, painters, electricians, plumbers, interior designers, solar engineers, and trade professionals across Nigeria on Zitro Market.',
      path: '/services',
      noindex: filtered,
      follow: true,
      jsonLd: filtered ? [] : [buildOrganizationJsonLd(), ...(b ? [b] : [])],
    });
  },
  errorComponent: () => (
    <PageErrorState
      title="Services could not load."
      message="Check your connection and try again."
      buttonLabel="Reload page"
      secondaryHome
    />
  ),
  component: ServicesPage,
});

function ServicesPage() {
  const search = Route.useSearch();
  const loaderData = Route.useLoaderData();
  const navigate = useNavigate();
  const loadMoreSentinelRef = useRef<HTMLDivElement | null>(null);

  const { data: taxData } = useSuspenseQuery(taxonomyQuery);

  const servicesInfinite = useInfiniteQuery({
    queryKey: ['services-marketplace-infinite', search.q, search.category, search.subcategory, search.city],
    initialPageParam: 1,
    initialData: () =>
      loaderData?.firstPage?.items
        ? {
            pages: [loaderData.firstPage],
            pageParams: [1],
          }
        : undefined,
    queryFn: ({ pageParam }) =>
      getServicesMarketplaceFn({
        data: {
          q: search.q,
          category: search.category,
          subcategory: search.subcategory,
          city: search.city,
          page: Number(pageParam) || 1,
          limit: SERVICES_PAGE_SIZE,
          seed: `services-page-${search.q || 'all'}-${search.category || 'all'}-${search.subcategory || 'all'}`,
        },
      }),
    getNextPageParam: (lastPage, allPages) => {
      if ((lastPage as any)?.hasMore) {
        return allPages.length + 1;
      }
      const loadedCount = allPages.reduce((acc, p) => acc + (p?.items?.length ?? 0), 0);
      if ((lastPage?.items?.length ?? 0) >= SERVICES_PAGE_SIZE && loadedCount < (lastPage?.total ?? 0)) {
        return allPages.length + 1;
      }
      return undefined;
    },
    staleTime: 30_000,
  });

  const [searchInput, setSearchInput] = useState(search.q);
  const [cityInput, setCityInput] = useState(search.city);

  const serviceNicheIds = new Set(
    taxData.niches.filter((n: any) => n.mode === 'service').map((n: any) => n.id)
  );
  const serviceCategories = taxData.categories.filter((c: any) => serviceNicheIds.has(c.niche_id));
  const populatedServiceCategories = serviceCategories.filter(
    (c: any) => (c.active_count ?? 0) > 0
  );

  const items = useMemo(() => {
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

  useEffect(() => {
    const sentinel = loadMoreSentinelRef.current;
    if (!sentinel || !servicesInfinite.hasNextPage) return;

    const observer = new IntersectionObserver(
      (entries) => {
        const first = entries[0];
        if (first?.isIntersecting && servicesInfinite.hasNextPage && !servicesInfinite.isFetchingNextPage) {
          void servicesInfinite.fetchNextPage();
        }
      },
      { rootMargin: '500px 0px' }
    );

    observer.observe(sentinel);
    return () => observer.disconnect();
  }, [
    servicesInfinite.hasNextPage,
    servicesInfinite.isFetchingNextPage,
    servicesInfinite.fetchNextPage,
    items.length,
  ]);

  const handleSearchSubmit = (e: React.FormEvent) => {
    e.preventDefault();
    void navigate({
      to: '/services',
      search: (prev) => ({
        ...prev,
        q: searchInput.trim(),
        city: cityInput.trim(),
      }),
    });
  };

  const handleCategorySelect = (catSlug: string) => {
    void navigate({
      to: '/services',
      search: (prev) => ({
        ...prev,
        category: prev.category === catSlug ? '' : catSlug,
        subcategory: '',
      }),
    });
  };

  const activeCategoryObj = serviceCategories.find((c: any) => c.slug === search.category);

  return (
    <main className="mx-auto min-h-[75vh] max-w-7xl px-4 py-8 sm:px-6 lg:px-8">
      {/* Hero Section */}
      <div className="relative overflow-hidden rounded-3xl bg-linear-to-br from-primary/10 via-background to-secondary/30 p-8 sm:p-12 border">
        <div className="max-w-2xl space-y-4">
          <div className="inline-flex items-center gap-2 rounded-full border bg-background/80 px-3 py-1 text-xs font-bold text-primary shadow-xs">
            <Wrench className="size-3.5" />
            <span>TRADE ARTISANS & SERVICE PROFESSIONALS</span>
          </div>
          <h1 className="font-display text-3xl font-extrabold tracking-tight sm:text-4xl text-foreground">
            The skilled hands and experts behind your project.
          </h1>
          <p className="text-sm leading-relaxed text-muted-foreground">
            Discover verified master tilers, painters, electricians, solar contractors, interior decorators, and bespoke tailors. Inspect real portfolio work, compare structured pricing, and chat directly on WhatsApp.
          </p>

          {/* Search Bar */}
          <form onSubmit={handleSearchSubmit} className="mt-6 flex flex-col gap-2.5 sm:flex-row">
            <div className="relative flex-1">
              <Search className="absolute left-3.5 top-1/2 -translate-y-1/2 size-4 text-muted-foreground" />
              <Input
                value={searchInput}
                onChange={(e) => setSearchInput(e.target.value)}
                placeholder="Search services, e.g. Tiling, POP Ceiling, Solar, Tailoring…"
                className="pl-10 text-xs sm:text-sm h-11 bg-background"
              />
              {searchInput && (
                <button
                  type="button"
                  onClick={() => setSearchInput('')}
                  className="absolute right-3 top-1/2 -translate-y-1/2 text-muted-foreground hover:text-foreground"
                >
                  <X className="size-4" />
                </button>
              )}
            </div>

            <div className="relative sm:w-48">
              <MapPin className="absolute left-3.5 top-1/2 -translate-y-1/2 size-4 text-muted-foreground" />
              <Input
                value={cityInput}
                onChange={(e) => setCityInput(e.target.value)}
                placeholder="City (e.g. Abuja)"
                className="pl-10 text-xs sm:text-sm h-11 bg-background"
              />
            </div>

            <Button type="submit" className="h-11 px-6 font-semibold">
              Find Services
            </Button>
          </form>
        </div>
      </div>

      {/* Category Pills Navigation */}
      <div className="mt-8 space-y-3">
        <div className="flex items-center justify-between">
          <h2 className="text-xs font-bold uppercase tracking-wider text-muted-foreground">
            Browse by Discipline
          </h2>
          {search.category && (
            <button
              type="button"
              onClick={() => handleCategorySelect('')}
              className="text-xs font-semibold text-primary hover:underline"
            >
              Clear Category Filter
            </button>
          )}
        </div>

        <div className="flex gap-2 overflow-x-auto pb-2 scrollbar-none">
          <button
            type="button"
            onClick={() => handleCategorySelect('')}
            className={`shrink-0 rounded-full px-4 py-1.5 text-xs font-semibold transition ${
              !search.category
                ? 'bg-primary text-primary-foreground shadow-sm'
                : 'border bg-card text-foreground hover:bg-secondary'
            }`}
          >
            All Services
          </button>
          {serviceCategories.map((c: any) => {
            const isSelected = search.category === c.slug;
            return (
              <button
                key={c.id}
                type="button"
                onClick={() => handleCategorySelect(c.slug)}
                className={`shrink-0 rounded-full px-4 py-1.5 text-xs font-semibold transition ${
                  isSelected
                    ? 'bg-primary text-primary-foreground shadow-sm'
                    : 'border bg-card text-foreground hover:bg-secondary'
                }`}
              >
                {c.name}
              </button>
            );
          })}
        </div>
      </div>

      {/* Active Filter Badges */}
      {(search.category || search.q || search.city) && (
        <div className="mt-4 flex flex-wrap items-center gap-2 text-xs">
          <span className="font-semibold text-muted-foreground">Active Filters:</span>
          {activeCategoryObj && (
            <span className="inline-flex items-center gap-1 rounded-full bg-primary/10 px-3 py-1 font-bold text-primary">
              Category: {activeCategoryObj.name}
              <button type="button" onClick={() => handleCategorySelect('')}>
                <X className="size-3" />
              </button>
            </span>
          )}
          {search.q && (
            <span className="inline-flex items-center gap-1 rounded-full bg-secondary px-3 py-1 font-medium">
              Query: "{search.q}"
              <button
                type="button"
                onClick={() => {
                  setSearchInput('');
                  void navigate({ to: '/services', search: (p) => ({ ...p, q: '' }) });
                }}
              >
                <X className="size-3" />
              </button>
            </span>
          )}
          {search.city && (
            <span className="inline-flex items-center gap-1 rounded-full bg-secondary px-3 py-1 font-medium">
              City: {search.city}
              <button
                type="button"
                onClick={() => {
                  setCityInput('');
                  void navigate({ to: '/services', search: (p) => ({ ...p, city: '' }) });
                }}
              >
                <X className="size-3" />
              </button>
            </span>
          )}
          <Button
            variant="ghost"
            size="sm"
            className="h-7 text-xs"
            onClick={() => {
              setSearchInput('');
              setCityInput('');
              void navigate({ to: '/services', search: () => ({ q: '', category: '', subcategory: '', city: '' }) });
            }}
          >
            Reset All
          </Button>
        </div>
      )}

      {/* Results Header */}
      <div className="mt-8 flex items-center justify-between border-b pb-4">
        <div>
          <h2 className="font-display text-xl font-bold">
            {activeCategoryObj ? activeCategoryObj.name : 'Published Services & Portfolios'}
          </h2>
          <p className="text-xs text-muted-foreground">
            Verified professionals and portfolios across Zitro Market.
          </p>
        </div>
        <Button asChild variant="outline" size="sm">
          <Link to="/sell" rel="nofollow">
            <Plus className="mr-1.5 size-3.5" /> Offer Your Services
          </Link>
        </Button>
      </div>

      {/* Services Grid */}
      {items.length === 0 ? (
        <div className="mt-12 rounded-2xl border border-dashed p-12 text-center space-y-4">
          <Briefcase className="mx-auto size-12 text-muted-foreground/60" />
          <h3 className="font-display text-lg font-bold">No Service Offerings Found</h3>
          <p className="mx-auto max-w-md text-xs text-muted-foreground">
            No service providers match your current filter parameters. Try expanding your search terms, removing city restrictions, or exploring another discipline.
          </p>
          <div className="flex justify-center gap-3 pt-2">
            <Button
              variant="outline"
              onClick={() => {
                setSearchInput('');
                setCityInput('');
                void navigate({ to: '/services', search: () => ({ q: '', category: '', subcategory: '', city: '' }) });
              }}
            >
              View All Services
            </Button>
            <Button asChild>
              <Link to="/search" rel="nofollow" search={{ q: '', type: 'all', category: '', sub: '', state: '', city: '' }}>
                Explore Products
              </Link>
            </Button>
          </div>
        </div>
      ) : (
        <div className="mt-6 grid grid-cols-2 gap-3 md:grid-cols-4">
          {items.map((s: any) => (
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
                city: s.city || s.store?.city,
                state: s.state || s.store?.state,
                // Service media is not guaranteed to arrive in position order.
                // Resolve flat discovery primary media first, then sorted nested media.
                primary_media_path:
                  s.primary_media_path ??
                  s.primary_path ??
                  [...(s.service_media ?? [])]
                    .sort((a: any, b: any) => Number(a.position ?? 0) - Number(b.position ?? 0))
                    .find((item: any) => item.media?.storage_path)?.media?.storage_path ??
                  null,
                primary_media_kind:
                  s.primary_media_kind ??
                  [...(s.service_media ?? [])]
                    .sort((a: any, b: any) => Number(a.position ?? 0) - Number(b.position ?? 0))
                    .find((item: any) => item.media?.storage_path)?.media?.kind ??
                  'image',
                category_name: s.category?.name ?? null,
                seller_id: s.seller?.id,
                seller_name: s.store?.display_name ?? null,
                seller_slug: s.store?.slug ?? null,
                seller_avatar_path: s.store?.avatar?.storage_path ?? null,
                seller_verified: s.seller?.is_verified ?? false,
                seller_whatsapp: s.seller?.whatsapp_e164 ?? null,
              }}
            />
          ))}
        </div>
      )}

      {/* Automatic scroll sentinel */}
      <div ref={loadMoreSentinelRef} className="h-6 w-full" aria-hidden="true" />
      {servicesInfinite.isFetchingNextPage && (
        <div className="flex items-center justify-center gap-2 py-6 text-xs font-medium text-muted-foreground">
          <Loader2 className="size-4 animate-spin text-primary" />
          <span>Loading more services…</span>
        </div>
      )}

      {/* Artisan / Seller Onboarding CTA Banner (only populated service categories linked) */}
      {populatedServiceCategories.length > 0 && (
        <section aria-label="Service category directory" className="mt-10 border-t pt-6">
          <h2 className="font-display text-sm font-bold text-foreground">Browse Service Disciplines</h2>
          <nav aria-label="Service categories" className="mt-3 flex flex-wrap gap-1.5">
            {populatedServiceCategories.map((c: any) => (
              <Link
                key={c.slug}
                to="/c/$category"
                params={{ category: c.slug }}
                className="rounded-lg border bg-card px-2.5 py-1 text-xs font-medium text-muted-foreground transition hover:border-primary hover:text-foreground"
              >
                {c.name}
              </Link>
            ))}
          </nav>
        </section>
      )}
      <div className="mt-16 rounded-3xl border bg-card p-8 sm:p-10 text-center shadow-xs">
        <Sparkles className="mx-auto size-10 text-primary" />
        <h2 className="mt-3 font-display text-2xl font-bold">
          Are you a craftsman, technician or service business?
        </h2>
        <p className="mx-auto mt-2 max-w-xl text-xs sm:text-sm text-muted-foreground leading-relaxed">
          Launch your verified showroom on Zitro Market. Feature your portfolio videos and photos, specify your rates, receive inquiries on WhatsApp, and reach clients searching for your expertise.
        </p>
        <div className="mt-6 flex justify-center gap-3">
          <Button asChild size="lg">
            <Link to="/sell" rel="nofollow">
              <Store className="mr-2 size-4" /> Open Your Service Showroom
            </Link>
          </Button>
        </div>
      </div>
    </main>
  );
}
