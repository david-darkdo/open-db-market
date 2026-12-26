import { Link } from '@tanstack/react-router';
import { ChevronLeft, ChevronRight, FolderOpen, Layers } from 'lucide-react';
import { ListingCard } from '@/components/ListingCard';
import { ServiceCard } from '@/components/ServiceCard';
import { publicMediaUrl } from '@/lib/format';
import { Button } from '@/components/ui/button';

export interface CategoryLandingData {
  mode: 'product' | 'service';
  category: {
    id: string;
    name: string;
    slug: string;
    description: string | null;
    image_path: string | null;
    niche: {
      id: string;
      name: string;
      slug: string;
      mode: 'product' | 'service';
      description: string | null;
    } | null;
  };
  subcategory: {
    id: string;
    name: string;
    slug: string;
    description: string | null;
    category_id: string;
    active_count?: number;
  } | null;
  subcategories: Array<{
    id: string;
    name: string;
    slug: string;
    description: string | null;
    category_id: string;
    active_count?: number;
  }>;
  siblingCategories: Array<{
    id: string;
    name: string;
    slug: string;
    image_path: string | null;
    active_count?: number;
  }>;
  page: number;
  pageSize: number;
  total: number;
  totalPages: number;
  hasMore: boolean;
  products: any[];
  services: any[];
}

export function CategoryLandingView({ data }: { data: CategoryLandingData }) {
  const {
    mode,
    category,
    subcategory,
    subcategories,
    siblingCategories,
    page,
    total,
    totalPages,
    products,
    services,
  } = data;

  const populatedSubcategories = subcategories.filter(
    (subItem) => (subItem.active_count ?? 1) > 0 || subcategory?.slug === subItem.slug
  );
  const populatedSiblingCategories = siblingCategories.filter(
    (sib) => (sib.active_count ?? 1) > 0
  );

  const heading = subcategory ? `${subcategory.name} — ${category.name}` : category.name;
  const description =
    subcategory?.description ||
    category.description ||
    (mode === 'service'
      ? `Browse verified ${subcategory ? subcategory.name.toLowerCase() : category.name.toLowerCase()} service providers and trade professionals on Zitro Market.`
      : `Explore verified ${subcategory ? subcategory.name.toLowerCase() : category.name.toLowerCase()} products from trusted showrooms on Zitro Market.`);

  const catImage = publicMediaUrl(category.image_path, 'thumb');

  const pageNumbers: number[] = [];
  const startPage = Math.max(1, page - 2);
  const endPage = Math.min(totalPages, page + 2);
  for (let p = startPage; p <= endPage; p++) {
    pageNumbers.push(p);
  }

  return (
    <main className="mx-auto max-w-7xl px-3 pb-24 pt-4">
      {/* Crawlable Breadcrumb Navigation */}
      <nav aria-label="Breadcrumb" className="mb-4 flex flex-wrap items-center gap-1.5 text-xs text-muted-foreground">
        <Link to="/" className="font-medium hover:text-primary">
          Home
        </Link>
        {mode === 'service' && (
          <>
            <span aria-hidden="true">/</span>
            <Link to="/services" className="font-medium hover:text-primary">
              Services
            </Link>
          </>
        )}
        <span aria-hidden="true">/</span>
        {subcategory ? (
          <>
            <Link
              to="/c/$category"
              params={{ category: category.slug }}
              className="font-medium hover:text-primary"
            >
              {category.name}
            </Link>
            <span aria-hidden="true">/</span>
            <span className="font-semibold text-foreground" aria-current="page">
              {subcategory.name}
            </span>
          </>
        ) : (
          <span className="font-semibold text-foreground" aria-current="page">
            {category.name}
          </span>
        )}
      </nav>

      {/* Category Hero Header */}
      <header className="rounded-2xl border bg-card p-5 shadow-xs">
        <div className="flex flex-col gap-4 sm:flex-row sm:items-center sm:justify-between">
          <div className="flex items-start gap-3.5">
            {catImage ? (
              <img
                src={catImage}
                alt={category.name}
                className="size-14 shrink-0 rounded-2xl border object-cover"
              />
            ) : (
              <span className="grid size-14 shrink-0 place-items-center rounded-2xl border bg-primary/10 text-primary">
                <Layers className="size-6" />
              </span>
            )}
            <div>
              <div className="flex flex-wrap items-center gap-2">
                {category.niche?.name && (
                  <span className="rounded-full bg-primary/10 px-2.5 py-0.5 text-[11px] font-bold uppercase tracking-wider text-primary">
                    {category.niche.name}
                  </span>
                )}
                <span className="text-xs font-medium text-muted-foreground">
                  {total} {mode === 'service' ? (total === 1 ? 'service' : 'services') : total === 1 ? 'product' : 'products'}
                </span>
              </div>
              <h1 className="mt-1 font-display text-2xl font-extrabold text-foreground md:text-3xl">
                {heading}
              </h1>
              <p className="mt-1 max-w-3xl text-sm text-muted-foreground">{description}</p>
            </div>
          </div>
        </div>

        {/* Crawlable Subcategory Links (only populated subcategories to avoid noindex crawl waste) */}
        {populatedSubcategories.length > 0 && (
          <nav
            aria-label={`${category.name} subcategories`}
            className="mt-4 flex flex-wrap items-center gap-1.5 border-t pt-3.5"
          >
            <Link
              to="/c/$category"
              params={{ category: category.slug }}
              className={`rounded-full px-3.5 py-1 text-xs font-semibold transition ${
                !subcategory
                  ? 'bg-primary text-primary-foreground shadow-xs'
                  : 'border bg-background text-muted-foreground hover:bg-secondary hover:text-foreground'
              }`}
            >
              All {category.name}
            </Link>
            {populatedSubcategories.map((subItem) => {
              const isSelected = subcategory?.slug === subItem.slug;
              return (
                <Link
                  key={subItem.id}
                  to="/c/$category/$sub"
                  params={{ category: category.slug, sub: subItem.slug }}
                  className={`rounded-full px-3.5 py-1 text-xs font-semibold transition ${
                    isSelected
                      ? 'bg-primary text-primary-foreground shadow-xs'
                      : 'border bg-background text-muted-foreground hover:bg-secondary hover:text-foreground'
                  }`}
                >
                  {subItem.name}
                </Link>
              );
            })}
          </nav>
        )}
      </header>

      {/* Listings / Services Grid */}
      <section aria-label={`${heading} listings`} className="mt-6">
        {mode === 'product' ? (
          products.length > 0 ? (
            <div className="grid grid-cols-2 gap-3 md:grid-cols-4">
              {products.map((l: any) => (
                <ListingCard key={l.listing_id ?? l.slug} l={l} />
              ))}
            </div>
          ) : (
            <div className="rounded-2xl border border-dashed bg-card/50 px-6 py-16 text-center">
              <FolderOpen className="mx-auto size-10 text-muted-foreground" />
              <h2 className="mt-3 font-display text-lg font-bold text-foreground">
                No published products in {heading} yet
              </h2>
              <p className="mx-auto mt-1 max-w-md text-xs text-muted-foreground">
                Verified merchants are adding inventory across our categories. Explore related categories below or browse the full marketplace.
              </p>
              <div className="mt-5 flex justify-center gap-3">
                <Button asChild variant="outline" size="sm">
                  <Link to="/">Browse Marketplace</Link>
                </Button>
                {subcategory && (
                  <Button asChild size="sm">
                    <Link to="/c/$category" params={{ category: category.slug }}>
                      View all {category.name}
                    </Link>
                  </Button>
                )}
              </div>
            </div>
          )
        ) : services.length > 0 ? (
          <div className="grid grid-cols-2 gap-3 md:grid-cols-4">
            {services.map((s: any) => {
              const primaryMedia = s.service_media?.[0]?.media;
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
                    primary_media_path: s.primary_media_path ?? s.primary_path ?? primaryMedia?.storage_path ?? null,
                    primary_media_kind: s.primary_media_kind ?? primaryMedia?.kind ?? 'image',
                    category_name: s.category?.name ?? category.name,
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
        ) : (
          <div className="rounded-2xl border border-dashed bg-card/50 px-6 py-16 text-center">
            <FolderOpen className="mx-auto size-10 text-muted-foreground" />
            <h2 className="mt-3 font-display text-lg font-bold text-foreground">
              No published services in {heading} yet
            </h2>
            <p className="mx-auto mt-1 max-w-md text-xs text-muted-foreground">
              Verified service providers are onboarding in this category. Explore related service disciplines below.
            </p>
            <div className="mt-5 flex justify-center gap-3">
              <Button asChild variant="outline" size="sm">
                <Link to="/services">Explore All Services</Link>
              </Button>
              {subcategory && (
                <Button asChild size="sm">
                  <Link to="/c/$category" params={{ category: category.slug }}>
                    View all {category.name}
                  </Link>
                </Button>
              )}
            </div>
          </div>
        )}

        {/* Crawlable HTML Pagination (<a href>) */}
        {totalPages > 1 && (
          <nav
            aria-label="Pagination"
            className="mt-8 flex flex-wrap items-center justify-center gap-2"
          >
            {page > 1 &&
              (subcategory ? (
                <Link
                  to="/c/$category/$sub"
                  params={{ category: category.slug, sub: subcategory.slug }}
                  search={{ page: page - 1 }}
                  className="inline-flex items-center gap-1 rounded-lg border bg-card px-3 py-1.5 text-xs font-semibold hover:bg-secondary"
                >
                  <ChevronLeft className="size-3.5" /> Previous
                </Link>
              ) : (
                <Link
                  to="/c/$category"
                  params={{ category: category.slug }}
                  search={{ page: page - 1 }}
                  className="inline-flex items-center gap-1 rounded-lg border bg-card px-3 py-1.5 text-xs font-semibold hover:bg-secondary"
                >
                  <ChevronLeft className="size-3.5" /> Previous
                </Link>
              ))}

            {pageNumbers.map((p) =>
              subcategory ? (
                <Link
                  key={p}
                  to="/c/$category/$sub"
                  params={{ category: category.slug, sub: subcategory.slug }}
                  search={{ page: p }}
                  aria-current={p === page ? 'page' : undefined}
                  className={`inline-flex size-8 items-center justify-center rounded-lg text-xs font-bold transition ${
                    p === page
                      ? 'bg-primary text-primary-foreground'
                      : 'border bg-card text-foreground hover:bg-secondary'
                  }`}
                >
                  {p}
                </Link>
              ) : (
                <Link
                  key={p}
                  to="/c/$category"
                  params={{ category: category.slug }}
                  search={{ page: p }}
                  aria-current={p === page ? 'page' : undefined}
                  className={`inline-flex size-8 items-center justify-center rounded-lg text-xs font-bold transition ${
                    p === page
                      ? 'bg-primary text-primary-foreground'
                      : 'border bg-card text-foreground hover:bg-secondary'
                  }`}
                >
                  {p}
                </Link>
              )
            )}

            {page < totalPages &&
              (subcategory ? (
                <Link
                  to="/c/$category/$sub"
                  params={{ category: category.slug, sub: subcategory.slug }}
                  search={{ page: page + 1 }}
                  className="inline-flex items-center gap-1 rounded-lg border bg-card px-3 py-1.5 text-xs font-semibold hover:bg-secondary"
                >
                  Next <ChevronRight className="size-3.5" />
                </Link>
              ) : (
                <Link
                  to="/c/$category"
                  params={{ category: category.slug }}
                  search={{ page: page + 1 }}
                  className="inline-flex items-center gap-1 rounded-lg border bg-card px-3 py-1.5 text-xs font-semibold hover:bg-secondary"
                >
                  Next <ChevronRight className="size-3.5" />
                </Link>
              ))}
          </nav>
        )}
      </section>

      {/* Crawlable Location Discovery Links for Search Engines & Regional Browsing */}
      {(() => {
        const locationLinks = Array.isArray((category as unknown as { locationLinks?: unknown })?.locationLinks)
          ? (
              category as unknown as {
                locationLinks: Array<{
                  canonical_path: string;
                  label: string;
                  listing_count?: number;
                }>;
              }
            ).locationLinks
          : [];
        if (locationLinks.length === 0) return null;
        const scopeName =
          (subcategory as { name?: string } | null)?.name ??
          (category as { name?: string } | null)?.name ??
          'Category';
        return (
          <section aria-label="Popular locations" className="mt-12 border-t pt-8">
            <h2 className="font-display text-base font-bold text-foreground">
              {scopeName} by location
            </h2>
            <div className="mt-3 flex flex-wrap gap-2">
              {locationLinks.map((loc) => (
                <a
                  key={loc.canonical_path}
                  href={loc.canonical_path}
                  className="inline-flex items-center gap-1.5 rounded-xl border bg-card px-3.5 py-2 text-xs font-semibold text-foreground transition hover:border-primary hover:text-primary"
                >
                  <span>{loc.label}</span>
                  {typeof loc.listing_count === 'number' && loc.listing_count > 0 && (
                    <span className="text-muted-foreground">({loc.listing_count})</span>
                  )}
                </a>
              ))}
            </div>
          </section>
        );
      })()}

      {/* Related Categories Directory for Internal Linking (only populated categories) */}
      {populatedSiblingCategories.length > 0 && (
        <section aria-label="Related categories" className="mt-12 border-t pt-8">
          <h2 className="font-display text-base font-bold text-foreground">
            More in {category.niche?.name ?? (mode === 'service' ? 'Services' : 'Marketplace')}
          </h2>
          <div className="mt-3 flex flex-wrap gap-2">
            {populatedSiblingCategories.map((sib) => (
              <Link
                key={sib.id}
                to="/c/$category"
                params={{ category: sib.slug }}
                className="rounded-xl border bg-card px-3.5 py-2 text-xs font-semibold text-foreground transition hover:border-primary hover:text-primary"
              >
                {sib.name}
              </Link>
            ))}
          </div>
        </section>
      )}
    </main>
  );
}
