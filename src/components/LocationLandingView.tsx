import { Link } from "@tanstack/react-router";
import { BadgeCheck, ChevronRight, Compass, Layers, MapPin, Store } from "lucide-react";
import { ListingCard } from "@/components/ListingCard";
import { Button } from "@/components/ui/button";
import { publicMediaUrl } from "@/lib/format";
import { buildLocationLandingCopy, type LocationLandingData } from "@/lib/location-seo.functions";

export function LocationLandingView({ data }: { data: LocationLandingData }) {
  const copy = buildLocationLandingCopy(data);
  const { eligible_count, distinct_sellers } = data.eligibility;
  const page = data.pagination.page;

  const mapQueryParams = new URLSearchParams();
  mapQueryParams.set("tab", "location");
  mapQueryParams.set("category", data.category.slug);
  if (data.subcategory) mapQueryParams.set("subcategory", data.subcategory.slug);
  mapQueryParams.set("country", data.country.code);
  if (data.location?.entity_type === "city") {
    mapQueryParams.set("city", data.location.name);
  } else if (data.location?.entity_type === "region") {
    mapQueryParams.set("state", data.location.name);
  }
  const mapHref = `/search?${mapQueryParams.toString()}`;

  return (
    <main className="mx-auto max-w-6xl px-4 pb-24 pt-6">
      {/* Crawlable hierarchical breadcrumb */}
      <nav aria-label="Breadcrumb" className="mb-4 flex flex-wrap items-center gap-1.5 text-xs text-muted-foreground">
        <Link to="/" className="font-medium hover:text-primary">
          Home
        </Link>
        <ChevronRight className="size-3.5 shrink-0" aria-hidden="true" />
        <a
          href={`/l/${data.country.slug}/${data.category.slug}`}
          className={
            data.page_level === "country_category"
              ? "font-semibold text-foreground"
              : "font-medium hover:text-primary"
          }
          aria-current={data.page_level === "country_category" ? "page" : undefined}
        >
          {data.category.name} in {data.country.name}
        </a>
        {data.location && (
          <>
            <ChevronRight className="size-3.5 shrink-0" aria-hidden="true" />
            <a
              href={`/l/${data.country.slug}/${data.location.slug}/${data.category.slug}`}
              className={
                data.page_level === "location_category"
                  ? "font-semibold text-foreground"
                  : "font-medium hover:text-primary"
              }
              aria-current={data.page_level === "location_category" ? "page" : undefined}
            >
              {data.location.name}
            </a>
          </>
        )}
        {data.location && data.subcategory && (
          <>
            <ChevronRight className="size-3.5 shrink-0" aria-hidden="true" />
            <span className="font-semibold text-foreground" aria-current="page">
              {data.subcategory.name}
            </span>
          </>
        )}
      </nav>

      {/* Header & contextual summary */}
      <header className="mb-6 rounded-2xl border bg-card p-5 md:p-6">
        <div className="flex flex-wrap items-start justify-between gap-4">
          <div className="max-w-3xl">
            <h1 className="font-display text-2xl font-extrabold tracking-tight md:text-3xl">
              {copy.h1}
            </h1>
            <p className="mt-2 text-sm leading-relaxed text-muted-foreground">{copy.intro}</p>
            {eligible_count > 0 && (
              <div className="mt-3 flex flex-wrap items-center gap-x-4 gap-y-1.5 text-xs font-medium text-muted-foreground">
                <span className="inline-flex items-center gap-1 text-foreground">
                  <Layers className="size-3.5 text-primary" />
                  {eligible_count} active listing{eligible_count === 1 ? "" : "s"}
                </span>
                <span className="inline-flex items-center gap-1">
                  <Store className="size-3.5 text-primary" />
                  {distinct_sellers} seller{distinct_sellers === 1 ? "" : "s"}
                </span>
                {copy.priceRangeText && (
                  <span className="inline-flex items-center gap-1 text-foreground">
                    Price range: <strong className="font-semibold">{copy.priceRangeText}</strong>
                  </span>
                )}
              </div>
            )}
          </div>
          <div className="flex flex-wrap gap-2">
            <Button asChild variant="outline" size="sm">
              <a href={mapHref}>
                <Compass className="size-4" />
                View on map
              </a>
            </Button>
            <Button asChild variant="secondary" size="sm">
              <Link
                to={data.subcategory ? "/c/$category/$sub" : "/c/$category"}
                params={
                  data.subcategory
                    ? { category: data.category.slug, sub: data.subcategory.slug }
                    : { category: data.category.slug }
                }
              >
                All {data.subcategory?.name ?? data.category.name}
              </Link>
            </Button>
          </div>
        </div>
      </header>

      {/* Related populated subcategories (only eligible pages) */}
      {data.related_subcategories.length > 0 && (
        <section className="mb-6" aria-label="Popular subcategories">
          <h2 className="mb-2.5 text-xs font-bold uppercase tracking-wider text-muted-foreground">
            Browse {data.category.name} subcategories in {data.location?.name ?? data.country.name}
          </h2>
          <div className="flex flex-wrap gap-2">
            {data.related_subcategories.map((sub) => (
              <a
                key={sub.path}
                href={sub.path}
                className="inline-flex items-center gap-1.5 rounded-full border bg-card px-3 py-1.5 text-xs font-semibold hover:border-primary hover:text-primary"
              >
                <span>{sub.name}</span>
                {typeof sub.count === "number" && (
                  <span className="text-muted-foreground">({sub.count})</span>
                )}
              </a>
            ))}
          </div>
        </section>
      )}

      {/* Real product inventory */}
      {data.listings.length > 0 ? (
        <section aria-label="Listings">
          <div className="grid grid-cols-2 gap-3 sm:grid-cols-3 md:grid-cols-4">
            {data.listings.map((item) => {
              const displayCity =
                item.city && item.metro_city_name && item.city.toLowerCase() !== item.metro_city_name.toLowerCase()
                  ? `${item.city}, ${item.metro_city_name}`
                  : item.city;
              return (
                <ListingCard
                  key={item.id}
                  l={{
                    id: item.id,
                    slug: item.slug,
                    title: item.title,
                    amount: item.amount,
                    currency_code: item.currency_code,
                    price_unit: item.price_unit ?? null,
                    is_starting_price: item.is_starting_price ?? false,
                    city: displayCity,
                    primary_path: item.primary_path,
                    seller_name: item.seller_name,
                    seller_slug: item.seller_slug,
                    seller_verified: item.seller_verified,
                    seller_avatar_path: item.seller_avatar_path ?? null,
                  }}
                  sourceSurface="location_seo_landing"
                />
              );
            })}
          </div>

          {/* Crawl-friendly pagination */}
          {(page > 1 || data.pagination.has_more) && (
            <nav aria-label="Pagination" className="mt-8 flex items-center justify-center gap-3">
              {page > 1 && (
                <Button asChild variant="outline" size="sm">
                  <a href={page === 2 ? data.canonical_path : `${data.canonical_path}?page=${page - 1}`}>
                    Previous page
                  </a>
                </Button>
              )}
              <span className="text-xs font-medium text-muted-foreground">Page {page}</span>
              {data.pagination.has_more && (
                <Button asChild variant="outline" size="sm">
                  <a href={`${data.canonical_path}?page=${page + 1}`}>Next page</a>
                </Button>
              )}
            </nav>
          )}
        </section>
      ) : (
        <section className="rounded-2xl border border-dashed bg-card/50 p-8 text-center">
          <MapPin className="mx-auto mb-3 size-8 text-muted-foreground" />
          <h2 className="font-display text-lg font-bold">
            No active {data.subcategory?.name ?? data.category.name} listings in {data.location?.name ?? data.country.name} yet
          </h2>
          <p className="mx-auto mt-1.5 max-w-md text-sm text-muted-foreground">
            Explore broader locations or the full marketplace category below to discover active sellers.
          </p>
          <div className="mt-5 flex flex-wrap justify-center gap-2">
            {data.parent_links.map((link) => (
              <Button key={link.path} asChild variant="outline" size="sm">
                <a href={link.path}>{link.label}</a>
              </Button>
            ))}
          </div>
        </section>
      )}

      {/* Active Showrooms in this location */}
      {data.showrooms.length > 0 && (
        <section className="mt-10" aria-label="Active showrooms">
          <h2 className="mb-3 font-display text-lg font-bold">
            Showrooms supplying {data.subcategory?.name ?? data.category.name} in {data.location?.name ?? data.country.name}
          </h2>
          <div className="grid grid-cols-1 gap-3 sm:grid-cols-2 md:grid-cols-3">
            {data.showrooms.map((sh) => {
              const avatarUrl = publicMediaUrl(sh.avatar_path, "thumb");
              return (
                <Link
                  key={sh.slug}
                  to="/s/$slug"
                  params={{ slug: sh.slug }}
                  className="flex items-center gap-3 rounded-xl border bg-card p-3.5 transition-colors hover:border-primary"
                >
                  <span className="grid size-10 shrink-0 place-items-center overflow-hidden rounded-full border bg-secondary text-xs font-bold text-primary">
                    {avatarUrl ? (
                      <img src={avatarUrl} alt={sh.display_name} className="h-full w-full object-cover" loading="lazy" />
                    ) : (
                      sh.display_name.slice(0, 2).toUpperCase()
                    )}
                  </span>
                  <div className="min-w-0 flex-1">
                    <div className="flex items-center gap-1">
                      <span className="truncate text-sm font-bold">{sh.display_name}</span>
                      {sh.is_verified && <BadgeCheck className="size-4 shrink-0 text-primary" />}
                    </div>
                    <p className="truncate text-xs text-muted-foreground">
                      {sh.item_count} listing{sh.item_count === 1 ? "" : "s"}
                      {sh.city ? ` · ${sh.city}` : ""}
                    </p>
                  </div>
                </Link>
              );
            })}
          </div>
        </section>
      )}

      {/* Nearby / Sibling eligible locations & Parent navigation */}
      {(data.related_locations.length > 0 || data.parent_links.length > 0) && (
        <section className="mt-10 rounded-2xl border bg-card/60 p-5" aria-label="Related locations">
          {data.related_locations.length > 0 && (
            <div className="mb-5">
              <h2 className="mb-2.5 text-xs font-bold uppercase tracking-wider text-muted-foreground">
                {data.subcategory?.name ?? data.category.name} in nearby locations
              </h2>
              <div className="flex flex-wrap gap-2">
                {data.related_locations.map((loc) => (
                  <a
                    key={loc.path}
                    href={loc.path}
                    className="inline-flex items-center gap-1 rounded-full border bg-background px-3 py-1.5 text-xs font-medium hover:border-primary hover:text-primary"
                  >
                    <MapPin className="size-3 text-primary" />
                    <span>{loc.name}</span>
                    {typeof loc.count === "number" && (
                      <span className="text-muted-foreground">({loc.count})</span>
                    )}
                  </a>
                ))}
              </div>
            </div>
          )}

          {data.parent_links.length > 0 && (
            <div>
              <h2 className="mb-2.5 text-xs font-bold uppercase tracking-wider text-muted-foreground">
                Expand discovery
              </h2>
              <div className="flex flex-wrap gap-2">
                {data.parent_links.map((link) => (
                  <a
                    key={link.path}
                    href={link.path}
                    className="inline-flex items-center gap-1 rounded-lg border bg-background px-3 py-1.5 text-xs font-semibold hover:border-primary hover:text-primary"
                  >
                    {link.label}
                  </a>
                ))}
              </div>
            </div>
          )}
        </section>
      )}
    </main>
  );
}
