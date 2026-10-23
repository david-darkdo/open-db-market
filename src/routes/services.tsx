import { useState } from 'react';
import { createFileRoute, Link, useNavigate } from '@tanstack/react-router';
import { queryOptions, useSuspenseQuery } from '@tanstack/react-query';
import {
  Briefcase,
  ExternalLink,
  MapPin,
  MessageCircle,
  Search,
  Sparkles,
  Store,
  Video,
  Wrench,
  X,
} from 'lucide-react';
import { Button } from '@/components/ui/button';
import { Input } from '@/components/ui/input';
import { formatMoney, publicMediaUrl, whatsappLink } from '@/lib/format';
import { getServicesMarketplaceFn, getTaxonomyFn } from '@/lib/public.functions';
import { pageHead } from '@/lib/seo';

const servicesMarketplaceQuery = (q: string, category: string, subcategory: string, city: string) =>
  queryOptions({
    queryKey: ['services-marketplace', q, category, subcategory, city],
    queryFn: () => getServicesMarketplaceFn({ data: { q, category, subcategory, city, limit: 40 } }),
  });

const taxonomyQuery = queryOptions({
  queryKey: ['taxonomy'],
  queryFn: () => getTaxonomyFn(),
  staleTime: 5 * 60_000,
});

export const Route = createFileRoute('/services')({
  validateSearch: (s: Record<string, unknown>) => ({
    q: typeof s['q'] === 'string' ? s['q'] : '',
    category: typeof s['category'] === 'string' ? s['category'] : '',
    subcategory: typeof s['subcategory'] === 'string' ? s['subcategory'] : '',
    city: typeof s['city'] === 'string' ? s['city'] : '',
  }),
  loaderDeps: ({ search }) => search,
  loader: ({ context, deps }) =>
    Promise.all([
      context.queryClient.ensureQueryData(
        servicesMarketplaceQuery(deps.q, deps.category, deps.subcategory, deps.city)
      ),
      context.queryClient.ensureQueryData(taxonomyQuery),
    ]),
  head: () =>
    pageHead(
      'Service Providers & Artisans — Zitro Market',
      'Hire verified tilers, painters, electricians, plumbers, interior designers, solar engineers, and trade professionals across Nigeria on Zitro Market.'
    ),
  component: ServicesPage,
});

function ServicesPage() {
  const search = Route.useSearch();
  const navigate = useNavigate();

  const { data: marketplaceData } = useSuspenseQuery(
    servicesMarketplaceQuery(search.q, search.category, search.subcategory, search.city)
  );
  const { data: taxData } = useSuspenseQuery(taxonomyQuery);

  const [searchInput, setSearchInput] = useState(search.q);
  const [cityInput, setCityInput] = useState(search.city);

  // Filter service categories from taxonomy (niche mode: 'service')
  const serviceNicheIds = new Set(
    taxData.niches.filter((n: any) => n.mode === 'service').map((n: any) => n.id)
  );
  const serviceCategories = taxData.categories.filter((c: any) => serviceNicheIds.has(c.niche_id));

  const items = marketplaceData.items ?? [];
  const total = marketplaceData.total ?? items.length;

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
            Browse by Discipline ({serviceCategories.length} Categories)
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
            Showing {total} verified offering{total === 1 ? '' : 's'} across Zitro Market.
          </p>
        </div>
        <Button asChild variant="outline" size="sm">
          <Link to="/sell">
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
              <Link to="/search" search={{ q: '', category: '', niche: '', city: '', scope: 'all' }}>
                Explore Products
              </Link>
            </Button>
          </div>
        </div>
      ) : (
        <div className="mt-6 grid gap-6 sm:grid-cols-2 lg:grid-cols-3">
          {items.map((s: any) => {
            const primaryMedia = s.service_media?.[0]?.media;
            const primaryUrl = primaryMedia?.storage_path ? publicMediaUrl(primaryMedia.storage_path) : null;
            const isVideo = primaryMedia?.kind === 'video';
            const store = s.store;
            const seller = s.seller;
            const avatarUrl = store?.avatar?.storage_path ? publicMediaUrl(store.avatar.storage_path) : null;

            return (
              <article
                key={s.id}
                className="group flex flex-col justify-between overflow-hidden rounded-2xl border bg-card shadow-xs transition hover:shadow-md"
              >
                <div>
                  {/* Media Thumbnail */}
                  <div className="relative aspect-video w-full overflow-hidden bg-black/5">
                    {primaryUrl ? (
                      isVideo ? (
                        <div className="relative size-full bg-black/90">
                          <video src={primaryUrl} className="size-full object-cover" />
                          <div className="absolute inset-0 grid place-items-center bg-black/30">
                            <Video className="size-8 text-white drop-shadow" />
                          </div>
                        </div>
                      ) : (
                        <img
                          src={primaryUrl}
                          alt={s.title}
                          className="size-full object-cover transition duration-300 group-hover:scale-105"
                          loading="lazy"
                        />
                      )
                    ) : (
                      <div className="grid size-full place-items-center bg-secondary/50 text-xs text-muted-foreground">
                        <Briefcase className="size-8 opacity-40 mb-1" />
                        <span>Portfolio media coming soon</span>
                      </div>
                    )}

                    {s.category?.name && (
                      <span className="absolute left-3 top-3 rounded-full bg-background/90 px-3 py-1 text-[10px] font-extrabold uppercase tracking-wider text-primary shadow-sm backdrop-blur-xs">
                        {s.category.name}
                      </span>
                    )}
                  </div>

                  {/* Body Content */}
                  <div className="p-5 space-y-3">
                    <div className="flex items-start justify-between gap-3">
                      <h3 className="font-display text-base font-bold text-foreground line-clamp-2">
                        {s.title}
                      </h3>
                      {s.amount !== null && (
                        <div className="text-right shrink-0">
                          <span className="font-mono text-sm font-bold text-primary">
                            {s.is_starting_price ? 'From ' : ''}
                            {formatMoney(Number(s.amount), s.currency_code)}
                          </span>
                          {s.price_unit && (
                            <p className="text-[10px] text-muted-foreground">/ {s.price_unit}</p>
                          )}
                        </div>
                      )}
                    </div>

                    <p className="line-clamp-2 text-xs leading-relaxed text-muted-foreground">
                      {s.description}
                    </p>

                    {/* Capabilities & Specs Badges */}
                    {s.service_attribute_values && s.service_attribute_values.length > 0 && (
                      <div className="flex flex-wrap gap-1.5 pt-1">
                        {s.service_attribute_values.slice(0, 3).map((v: any) => {
                          const val = v.value_text ?? (v.value_number !== null ? String(v.value_number) : v.value_bool ? 'Yes' : 'No');
                          if (!val) return null;
                          return (
                            <span
                              key={v.id}
                              className="rounded-md bg-secondary/60 px-2 py-0.5 text-[10px] font-medium text-foreground"
                            >
                              {v.attr?.label}: {val}
                            </span>
                          );
                        })}
                        {s.service_attribute_values.length > 3 && (
                          <span className="rounded-md bg-secondary/60 px-1.5 py-0.5 text-[10px] text-muted-foreground">
                            +{s.service_attribute_values.length - 3} more
                          </span>
                        )}
                      </div>
                    )}

                    {/* Storefront Provider Info */}
                    {store && (
                      <div className="flex items-center gap-2.5 border-t pt-3">
                        {avatarUrl ? (
                          <img
                            src={avatarUrl}
                            alt={store.display_name}
                            className="size-8 rounded-full object-cover border"
                          />
                        ) : (
                          <div className="grid size-8 place-items-center rounded-full bg-primary/10 text-xs font-bold text-primary">
                            {store.display_name.charAt(0)}
                          </div>
                        )}
                        <div className="min-w-0 flex-1">
                          <Link
                            to="/s/$slug"
                            params={{ slug: store.slug }}
                            className="block truncate text-xs font-bold hover:text-primary transition"
                          >
                            {store.display_name}
                          </Link>
                          {(s.city || store.city) && (
                            <p className="flex items-center gap-1 text-[10px] text-muted-foreground truncate">
                              <MapPin className="size-2.5 shrink-0" />
                              {[s.city || store.city, s.state || store.state].filter(Boolean).join(', ')}
                            </p>
                          )}
                        </div>
                      </div>
                    )}
                  </div>
                </div>

                {/* Card Action Footer */}
                <div className="flex items-center gap-2 border-t bg-secondary/20 p-3.5">
                  {seller?.whatsapp_e164 && (
                    <Button asChild size="sm" variant="whatsapp" className="flex-1 text-xs">
                      <a
                        href={whatsappLink(seller.whatsapp_e164, s.title, [])}
                        target="_blank"
                        rel="noopener noreferrer"
                      >
                        <MessageCircle className="size-3.5" /> WhatsApp
                      </a>
                    </Button>
                  )}
                  {store && (
                    <Button asChild size="sm" variant="outline" className="text-xs">
                      <Link to="/s/$slug" params={{ slug: store.slug }}>
                        Showroom <ExternalLink className="ml-1 size-3" />
                      </Link>
                    </Button>
                  )}
                </div>
              </article>
            );
          })}
        </div>
      )}

      {/* Artisan / Seller Onboarding CTA Banner */}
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
            <Link to="/sell">
              <Store className="mr-2 size-4" /> Open Your Service Showroom
            </Link>
          </Button>
        </div>
      </div>
    </main>
  );
}
